package com.clinicsystem.api.https

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.math.BigInteger
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.security.KeyFactory
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PublicKey
import java.security.Signature
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.security.interfaces.ECPublicKey
import java.util.Base64
import java.util.UUID
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import kotlin.concurrent.thread
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Runs [AcmeClient] against a strict in-process fake CA that checks what a real one checks: every request is a
 * JWS signed with the account key (verified here with the JDK), nonces are single-use, `url` matches, the DNS-01
 * value is the RFC 8555 key authorization digest, and the CSR is signed by its own key and names the domain.
 */
class AcmeAndTlsTest {
    private val json = Json
    private val servers = mutableListOf<() -> Unit>()

    @AfterTest
    fun tearDown() = servers.forEach { it() }

    private fun dec(s: String) = Base64.getUrlDecoder().decode(s)

    private class FakeCa(val base: String) {
        val nonces = mutableSetOf<String>()
        var accountKey: PublicKey? = null
        var publishedTxt: String? = null
        var expectedTxt: String? = null
        var csrDomainOk = false
        var csrSignatureOk = false
        var badNonceOnce = true
        var status = "pending"
    }

    private fun jwkToKey(jwk: JsonObject): ECPublicKey {
        val params = (KeyFactory.getInstance("EC").let { newEcKeyPair().public as ECPublicKey }).params
        val x = BigInteger(1, dec(jwk["x"]!!.jsonPrimitive.content))
        val y = BigInteger(1, dec(jwk["y"]!!.jsonPrimitive.content))
        return KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(ECPoint(x, y), params)) as ECPublicKey
    }

    /** r||s back to DER so the JDK can verify the ES256 signature independently. */
    private fun rawToDer(raw: ByteArray): ByteArray {
        fun int(b: ByteArray): ByteArray {
            val v = BigInteger(1, b).toByteArray()
            return byteArrayOf(0x02, v.size.toByte()) + v
        }
        val body = int(raw.copyOfRange(0, 32)) + int(raw.copyOfRange(32, 64))
        return byteArrayOf(0x30, body.size.toByte()) + body
    }

    private fun startFakeCa(domain: String): FakeCa {
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        val ca = FakeCa("http://127.0.0.1:${server.address.port}")
        servers += { server.stop(0) }
        val certPem = javaClass.getResource("/https/test-cert.pem")!!.readText()

        fun respond(ex: HttpExchange, code: Int, body: String, headers: Map<String, String> = emptyMap()) {
            val nonce = UUID.randomUUID().toString().also { ca.nonces += it }
            ex.responseHeaders.add("Replay-Nonce", nonce)
            headers.forEach { (k, v) -> ex.responseHeaders.add(k, v) }
            val bytes = body.toByteArray()
            ex.sendResponseHeaders(code, if (ex.requestMethod == "HEAD") -1 else bytes.size.toLong())
            if (ex.requestMethod != "HEAD") ex.responseBody.use { it.write(bytes) } else ex.close()
        }

        server.createContext("/") { ex ->
            val path = ex.requestURI.path
            if (path == "/dir") {
                respond(ex, 200, """{"newNonce":"${ca.base}/nonce","newAccount":"${ca.base}/acct","newOrder":"${ca.base}/order"}""")
                return@createContext
            }
            if (path == "/nonce") return@createContext respond(ex, 200, "")

            // Every other call: a verified JWS.
            val jws = json.parseToJsonElement(ex.requestBody.readBytes().decodeToString()).jsonObject
            val protected = json.parseToJsonElement(dec(jws["protected"]!!.jsonPrimitive.content).decodeToString()).jsonObject
            val nonce = protected["nonce"]!!.jsonPrimitive.content
            if (!ca.nonces.remove(nonce) || ca.badNonceOnce.also { ca.badNonceOnce = false }) {
                return@createContext respond(ex, 400, """{"type":"urn:ietf:params:acme:error:badNonce"}""")
            }
            check(protected["url"]!!.jsonPrimitive.content == ca.base + path) { "url mismatch" }
            check(protected["alg"]!!.jsonPrimitive.content == "ES256")
            val key = protected["jwk"]?.let { jwkToKey(it.jsonObject) }?.also { ca.accountKey = it } ?: ca.accountKey!!
            if (protected["kid"] != null) check(protected["kid"]!!.jsonPrimitive.content == "${ca.base}/acct/1")
            val signed = "${jws["protected"]!!.jsonPrimitive.content}.${jws["payload"]!!.jsonPrimitive.content}".toByteArray()
            val ok = Signature.getInstance("SHA256withECDSA").run {
                initVerify(key); update(signed); verify(rawToDer(dec(jws["signature"]!!.jsonPrimitive.content)))
            }
            check(ok) { "bad signature on $path" }
            val payload = jws["payload"]!!.jsonPrimitive.content.let { if (it.isEmpty()) null else json.parseToJsonElement(dec(it).decodeToString()).jsonObject }

            when (path) {
                "/acct" -> respond(ex, 201, "{}", mapOf("Location" to "${ca.base}/acct/1"))
                "/order" -> {
                    check(payload.toString().contains(domain))
                    respond(ex, 201, """{"status":"pending","authorizations":["${ca.base}/authz"],"finalize":"${ca.base}/finalize"}""", mapOf("Location" to "${ca.base}/order/1"))
                }
                "/authz" -> {
                    val thumb = Base64.getUrlEncoder().withoutPadding().encodeToString(
                        MessageDigest.getInstance("SHA-256").digest(
                            """{"crv":"P-256","kty":"EC","x":"${ecX(key)}","y":"${ecY(key)}"}""".toByteArray(),
                        ),
                    )
                    ca.expectedTxt = Base64.getUrlEncoder().withoutPadding().encodeToString(
                        MessageDigest.getInstance("SHA-256").digest("tok123.$thumb".toByteArray()),
                    )
                    respond(ex, 200, """{"status":"${ca.status}","challenges":[{"type":"http-01","url":"x","token":"t"},{"type":"dns-01","url":"${ca.base}/chall","token":"tok123"}]}""")
                }
                "/chall" -> {
                    ca.status = if (ca.publishedTxt == ca.expectedTxt) "valid" else "invalid"
                    respond(ex, 200, "{}")
                }
                "/finalize" -> {
                    val csr = dec(payload!!["csr"]!!.jsonPrimitive.content)
                    ca.csrDomainOk = String(csr, Charsets.ISO_8859_1).contains(domain)
                    ca.csrSignatureOk = verifyCsr(csr)
                    // Kept for an independent check with `openssl req -inform DER -verify` when debugging.
                    File(System.getProperty("java.io.tmpdir"), "clinicsystem-test.csr").writeBytes(csr)
                    respond(ex, 200, "{}")
                }
                "/order/1" -> respond(ex, 200, """{"status":"valid","certificate":"${ca.base}/cert"}""")
                "/cert" -> respond(ex, 200, certPem)
                else -> respond(ex, 404, "{}")
            }
        }
        server.start()
        return ca
    }

    private fun ecX(k: PublicKey) = Base64.getUrlEncoder().withoutPadding().encodeToString(fixed((k as ECPublicKey).w.affineX))
    private fun ecY(k: PublicKey) = Base64.getUrlEncoder().withoutPadding().encodeToString(fixed((k as ECPublicKey).w.affineY))
    private fun fixed(v: BigInteger): ByteArray {
        val r = v.toByteArray()
        return if (r.size > 32) r.copyOfRange(r.size - 32, r.size) else ByteArray(32 - r.size) + r
    }

    /** Splits the CSR's outer SEQUENCE and checks its signature with the public key it carries. */
    private fun verifyCsr(csr: ByteArray): Boolean {
        fun lenAt(i: Int): Pair<Int, Int> { // (length, header size) for the element starting at i
            val b = csr[i + 1].toInt() and 0xff
            return if (b < 0x80) b to 2 else {
                val n = b and 0x7f
                var len = 0
                for (k in 0 until n) len = (len shl 8) or (csr[i + 2 + k].toInt() and 0xff)
                len to 2 + n
            }
        }
        val (_, outerHeader) = lenAt(0)
        val infoStart = outerHeader
        val (infoLen, infoHeader) = lenAt(infoStart)
        val info = csr.copyOfRange(infoStart, infoStart + infoHeader + infoLen)
        val algStart = infoStart + infoHeader + infoLen
        val (algLen, algHeader) = lenAt(algStart)
        val sigStart = algStart + algHeader + algLen
        val (sigLen, sigHeader) = lenAt(sigStart)
        val signature = csr.copyOfRange(sigStart + sigHeader + 1, sigStart + sigHeader + sigLen) // skip unused-bits byte
        // SubjectPublicKeyInfo is the third element of the info SEQUENCE; locate it by its EC algorithm OID prefix.
        val spkiStart = (0 until info.size - 10).first { i ->
            info[i] == 0x30.toByte() && info[i + 2] == 0x30.toByte() && info[i + 4] == 0x06.toByte() && info[i + 5] == 0x07.toByte()
        }
        val spkiLen = (info[spkiStart + 1].toInt() and 0xff) + 2
        val pub = KeyFactory.getInstance("EC").generatePublic(java.security.spec.X509EncodedKeySpec(info.copyOfRange(spkiStart, spkiStart + spkiLen)))
        return Signature.getInstance("SHA256withECDSA").run { initVerify(pub); update(info); verify(signature) }
    }

    @Test
    fun `gets a certificate through dns-01 against a strict fake CA`() {
        val domain = "azotest.duckdns.org"
        val ca = startFakeCa(domain)
        var cleared = false
        val client = AcmeClient(
            directoryUrl = "${ca.base}/dir",
            accountKey = newEcKeyPair(),
            setTxt = { ca.publishedTxt = it },
            clearTxt = { cleared = true },
            propagationDelayMs = 0,
            pollIntervalMs = 0,
        )
        val (chain, _) = client.obtainCertificate(domain)

        assertTrue(readCertificateChain(chain).single().subjectX500Principal.name.contains(domain))
        assertEquals(ca.expectedTxt, ca.publishedTxt)
        assertTrue(cleared, "TXT record is removed afterwards")
        assertTrue(ca.csrDomainOk, "CSR names the domain")
        assertTrue(ca.csrSignatureOk, "CSR is signed by its own key")
    }

    @Test
    fun `serves https with the certificate and forwards to the plain port with the caller address`() {
        val backend = ServerSocket(0, 5, java.net.InetAddress.getLoopbackAddress())
        servers += { backend.close() }
        var seenHead = ""
        thread(isDaemon = true) {
            backend.accept().use { s ->
                val reader = s.getInputStream().bufferedReader(Charsets.ISO_8859_1)
                seenHead = generateSequence { reader.readLine() }.takeWhile { it.isNotEmpty() }.joinToString("\n")
                s.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                s.getOutputStream().flush()
            }
        }
        val port = ServerSocket(0).use { it.localPort }
        val proxy = TlsProxy(port = port, backendPort = backend.localPort)
        servers += { proxy.stop() }
        val chain = readCertificateChain(javaClass.getResource("/https/test-cert.pem")!!.readText())
        val keyPem = javaClass.getResource("/https/test-key.pem")!!.readText()
        val key = KeyFactory.getInstance("EC").generatePrivate(java.security.spec.PKCS8EncodedKeySpec(pemBlocks(keyPem, "PRIVATE KEY").single()))
        proxy.updateCertificate(chain, key)
        proxy.start()

        // A client that trusts exactly this certificate, the way a browser trusts Let's Encrypt's.
        val trust = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null, null); setCertificateEntry("ca", chain.first()) }
        val ssl = SSLContext.getInstance("TLS").apply {
            init(null, TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(trust) }.trustManagers, null)
        }
        val socket = ssl.socketFactory.createSocket("127.0.0.1", port) as SSLSocket
        socket.use {
            it.startHandshake()
            assertEquals(chain.first(), it.session.peerCertificates.first())
            it.outputStream.write("GET /health HTTP/1.1\r\nHost: azotest.duckdns.org\r\nX-Forwarded-For: 6.6.6.6\r\n\r\n".toByteArray())
            it.outputStream.flush()
            val response = it.inputStream.readBytes().decodeToString()
            assertTrue(response.startsWith("HTTP/1.1 200 OK"), response)
            assertTrue(response.endsWith("ok"))
        }
        assertTrue(seenHead.startsWith("GET /health HTTP/1.1"), seenHead)
        assertTrue(seenHead.contains("X-Forwarded-For: 127.0.0.1"), seenHead)
        assertTrue(!seenHead.contains("6.6.6.6"), seenHead)
        assertTrue(seenHead.contains("X-Forwarded-Proto: https"), seenHead)
    }

    @Test
    fun `local https points duckdns at the lan address and installs the certificate`() {
        val domain = "azotest.duckdns.org"
        val ca = startFakeCa(domain)
        val updates = mutableListOf<String>()
        val duck = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
            createContext("/update") { ex ->
                val q = ex.requestURI.rawQuery
                updates += q
                if ("txt=" in q && "clear=" !in q) ca.publishedTxt = Regex("txt=([^&]*)").find(q)!!.groupValues[1]
                val body = (if ("token=good" in q) "OK" else "KO").toByteArray()
                ex.sendResponseHeaders(200, body.size.toLong()); ex.responseBody.use { it.write(body) }
            }
            start()
        }
        servers += { duck.stop(0) }
        val dir = kotlin.io.path.createTempDirectory("https-test").toFile()
        servers += { dir.deleteRecursively() }
        val port = ServerSocket(0).use { it.localPort }
        val duckDns = DuckDns("azotest", "good", baseUrl = "http://127.0.0.1:${duck.address.port}/update")
        val config = com.clinicsystem.core.config.AppConfig.load { k -> mapOf("HTTPS_PORT" to "$port", "DUCKDNS_DOMAIN" to "azotest", "DUCKDNS_TOKEN" to "good")[k] }
        val https = LocalHttps(
            config = config,
            duckDns = duckDns,
            proxy = TlsProxy(port = port, backendPort = 1),
            dir = dir,
            lanAddress = { "192.168.1.240" },
            acmeFactory = { key -> AcmeClient("${ca.base}/dir", key, duckDns::setTxt, duckDns::clearTxt, propagationDelayMs = 0, pollIntervalMs = 0) },
        )
        servers += { https.stop() }
        https.tick()

        assertTrue(updates.first().contains("ip=192.168.1.240"), updates.toString())
        assertTrue(updates.any { "clear=true" in it }, "TXT cleared")
        val status = LocalHttps.status.value
        assertTrue(status is LocalHttpsStatus.Ready, status.toString())
        assertEquals("https://azotest.duckdns.org:$port/", status.url)
        assertTrue(File(dir, "certificate.pem").isFile && File(dir, "acme-account.pem").isFile)

        // A wrong token is reported, not thrown away silently.
        val bad = DuckDns("azotest", "wrong", baseUrl = "http://127.0.0.1:${duck.address.port}/update")
        assertTrue(runCatching { bad.updateAddress("192.168.1.2") }.exceptionOrNull()?.message?.contains("token") == true)
    }
}
