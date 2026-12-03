package com.clinicsystem.api.https

import java.io.ByteArrayOutputStream
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.PKCS8EncodedKeySpec
import java.security.spec.X509EncodedKeySpec
import java.util.Base64

/*
 * The little cryptography ACME needs, written against java.security only so it runs unchanged on a desktop JVM
 * and on Android (no BouncyCastle, no java.net.http): EC P-256 keys, ES256 JWS signatures, a PKCS#10 request
 * and PEM files.
 */

internal fun b64url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

internal fun newEcKeyPair(): KeyPair =
    KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair()

/** Fixed 32-byte big-endian form of a P-256 coordinate (BigInteger may add a sign byte or drop leading zeros). */
private fun coordinate(v: BigInteger): ByteArray {
    val raw = v.toByteArray()
    return when {
        raw.size == 32 -> raw
        raw.size > 32 -> raw.copyOfRange(raw.size - 32, raw.size)
        else -> ByteArray(32 - raw.size) + raw
    }
}

/** RFC 7517 JWK of an EC P-256 public key, members in the RFC 7638 thumbprint order. */
internal fun ecJwkJson(key: ECPublicKey): String {
    val x = b64url(coordinate(key.w.affineX))
    val y = b64url(coordinate(key.w.affineY))
    return """{"crv":"P-256","kty":"EC","x":"$x","y":"$y"}"""
}

/** RFC 7638 thumbprint, used in the DNS-01 key authorization. */
internal fun jwkThumbprint(key: ECPublicKey): String =
    b64url(MessageDigest.getInstance("SHA-256").digest(ecJwkJson(key).toByteArray()))

/** ES256: SHA256withECDSA gives a DER SEQUENCE{r, s}; JWS wants r||s, each 32 bytes. */
internal fun es256(privateKey: PrivateKey, data: ByteArray): ByteArray {
    val der = Signature.getInstance("SHA256withECDSA").run {
        initSign(privateKey)
        update(data)
        sign()
    }
    // DER: 30 len 02 lenR R 02 lenS S (len may be long-form for > 127, never the case here)
    var i = 2
    if (der[1].toInt() and 0x80 != 0) i += der[1].toInt() and 0x7f
    require(der[i].toInt() == 0x02)
    val rLen = der[i + 1].toInt()
    val r = BigInteger(1, der.copyOfRange(i + 2, i + 2 + rLen))
    i += 2 + rLen
    require(der[i].toInt() == 0x02)
    val sLen = der[i + 1].toInt()
    val s = BigInteger(1, der.copyOfRange(i + 2, i + 2 + sLen))
    return coordinate(r) + coordinate(s)
}

// ---- minimal DER writer ----

private fun derLength(len: Int): ByteArray = when {
    len < 0x80 -> byteArrayOf(len.toByte())
    len < 0x100 -> byteArrayOf(0x81.toByte(), len.toByte())
    else -> byteArrayOf(0x82.toByte(), (len shr 8).toByte(), len.toByte())
}

internal fun der(tag: Int, vararg content: ByteArray): ByteArray {
    val body = ByteArrayOutputStream().apply { content.forEach { write(it) } }.toByteArray()
    return byteArrayOf(tag.toByte()) + derLength(body.size) + body
}

internal fun derOid(vararg arcs: Int): ByteArray {
    val out = ByteArrayOutputStream()
    out.write(40 * arcs[0] + arcs[1])
    for (arc in arcs.drop(2)) {
        val bytes = mutableListOf<Int>()
        var v = arc
        bytes.add(v and 0x7f)
        v = v shr 7
        while (v > 0) {
            bytes.add(0, (v and 0x7f) or 0x80)
            v = v shr 7
        }
        bytes.forEach { out.write(it) }
    }
    return der(0x06, out.toByteArray())
}

/**
 * PKCS#10 certificate request for [domain] (CN plus the subjectAltName Let's Encrypt actually uses), signed
 * with the EC [keyPair]. Returned as DER, which ACME's finalize wants base64url-encoded.
 */
internal fun buildCsr(domain: String, keyPair: KeyPair): ByteArray {
    val sequence = 0x30
    val set = 0x31
    val name = der(sequence, der(set, der(sequence, derOid(2, 5, 4, 3), der(0x0c, domain.toByteArray()))))
    val san = der(
        sequence,
        derOid(2, 5, 29, 17),
        der(0x04, der(sequence, der(0x82, domain.toByteArray()))),
    )
    val extensionRequest = der(sequence, derOid(1, 2, 840, 113549, 1, 9, 14), der(set, der(sequence, san)))
    val info = der(
        sequence,
        der(0x02, byteArrayOf(0)),
        name,
        keyPair.public.encoded, // already a DER SubjectPublicKeyInfo
        der(0xa0, extensionRequest),
    )
    val signature = Signature.getInstance("SHA256withECDSA").run {
        initSign(keyPair.private)
        update(info)
        sign()
    }
    val ecdsaWithSha256 = der(sequence, derOid(1, 2, 840, 10045, 4, 3, 2))
    return der(sequence, info, ecdsaWithSha256, der(0x03, byteArrayOf(0) + signature))
}

// ---- PEM ----

internal fun pem(type: String, der: ByteArray): String =
    "-----BEGIN $type-----\n" + Base64.getMimeEncoder(64, "\n".toByteArray()).encodeToString(der) + "\n-----END $type-----\n"

internal fun pemBlocks(text: String, type: String): List<ByteArray> =
    Regex("-----BEGIN $type-----([\\s\\S]*?)-----END $type-----").findAll(text)
        .map { Base64.getMimeDecoder().decode(it.groupValues[1]) }
        .toList()

internal fun readCertificateChain(pemText: String): List<X509Certificate> {
    val factory = CertificateFactory.getInstance("X.509")
    return pemBlocks(pemText, "CERTIFICATE").map { factory.generateCertificate(it.inputStream()) as X509Certificate }
}

internal fun readEcKeyPair(pemText: String): KeyPair {
    val pkcs8 = pemBlocks(pemText, "PRIVATE KEY").single()
    val publicDer = pemBlocks(pemText, "PUBLIC KEY").single()
    val factory = KeyFactory.getInstance("EC")
    return KeyPair(factory.generatePublic(X509EncodedKeySpec(publicDer)), factory.generatePrivate(PKCS8EncodedKeySpec(pkcs8)))
}

internal fun writeEcKeyPair(keyPair: KeyPair): String =
    pem("PRIVATE KEY", keyPair.private.encoded) + pem("PUBLIC KEY", keyPair.public.encoded)

// ---- X.509 (a clinic's own CA and the server certificate it signs) ----

private fun derTime(instant: java.time.Instant): ByteArray {
    val t = java.time.ZonedDateTime.ofInstant(instant, java.time.ZoneOffset.UTC)
    // UTCTime until 2049, GeneralizedTime after (RFC 5280 4.1.2.5)
    return if (t.year < 2050) {
        der(0x17, java.time.format.DateTimeFormatter.ofPattern("yyMMddHHmmss'Z'").format(t).toByteArray())
    } else {
        der(0x18, java.time.format.DateTimeFormatter.ofPattern("yyyyMMddHHmmss'Z'").format(t).toByteArray())
    }
}

private fun derName(commonName: String, organization: String?): ByteArray {
    val seq = 0x30
    val set = 0x31
    val rdns = mutableListOf<ByteArray>()
    if (organization != null) rdns += der(set, der(seq, derOid(2, 5, 4, 10), der(0x0c, organization.toByteArray())))
    rdns += der(set, der(seq, derOid(2, 5, 4, 3), der(0x0c, commonName.toByteArray())))
    return der(seq, *rdns.toTypedArray())
}

private fun extension(oid: ByteArray, critical: Boolean, value: ByteArray): ByteArray =
    if (critical) der(0x30, oid, der(0x01, byteArrayOf(0xff.toByte())), der(0x04, value))
    else der(0x30, oid, der(0x04, value))

internal class CertificateSpec(
    val subjectCn: String,
    val issuerCn: String,
    val organization: String?,
    val subjectPublicKey: java.security.PublicKey,
    val signingKey: PrivateKey,
    val notBefore: java.time.Instant,
    val notAfter: java.time.Instant,
    val isCa: Boolean,
    val dnsNames: List<String> = emptyList(),
    val ipAddresses: List<String> = emptyList(),
)

/** A v3 certificate signed with ECDSA-SHA256, built by hand so no BouncyCastle is needed (Android has none). */
internal fun buildCertificate(spec: CertificateSpec): X509Certificate {
    val seq = 0x30
    val serial = ByteArray(16).also { java.security.SecureRandom().nextBytes(it) }.also { it[0] = (it[0].toInt() and 0x7f).toByte() }
    val sigAlg = der(seq, derOid(1, 2, 840, 10045, 4, 3, 2))
    val skid = MessageDigest.getInstance("SHA-1").digest(spec.subjectPublicKey.encoded)
    val extensions = mutableListOf<ByteArray>()
    extensions += extension(derOid(2, 5, 29, 19), true, if (spec.isCa) der(seq, der(0x01, byteArrayOf(0xff.toByte())), der(0x02, byteArrayOf(0))) else der(seq))
    // keyUsage: CA -> keyCertSign|cRLSign ; server -> digitalSignature
    extensions += extension(derOid(2, 5, 29, 15), true, if (spec.isCa) der(0x03, byteArrayOf(1, 0x06)) else der(0x03, byteArrayOf(7, 0x80.toByte())))
    extensions += extension(derOid(2, 5, 29, 14), false, der(0x04, skid))
    if (!spec.isCa) {
        extensions += extension(derOid(2, 5, 29, 37), false, der(seq, derOid(1, 3, 6, 1, 5, 5, 7, 3, 1)))
        val names = spec.dnsNames.map { der(0x82, it.toByteArray()) } +
            spec.ipAddresses.map { der(0x87, java.net.InetAddress.getByName(it).address) }
        extensions += extension(derOid(2, 5, 29, 17), false, der(seq, *names.toTypedArray()))
    }
    val tbs = der(
        seq,
        der(0xa0, der(0x02, byteArrayOf(2))), // v3
        der(0x02, serial),
        sigAlg,
        derName(spec.issuerCn, spec.organization),
        der(seq, derTime(spec.notBefore), derTime(spec.notAfter)),
        derName(spec.subjectCn, spec.organization),
        spec.subjectPublicKey.encoded,
        der(0xa3, der(seq, *extensions.toTypedArray())),
    )
    val signature = Signature.getInstance("SHA256withECDSA").run {
        initSign(spec.signingKey)
        update(tbs)
        sign()
    }
    val certDer = der(seq, tbs, sigAlg, der(0x03, byteArrayOf(0) + signature))
    return CertificateFactory.getInstance("X.509").generateCertificate(certDer.inputStream()) as X509Certificate
}
