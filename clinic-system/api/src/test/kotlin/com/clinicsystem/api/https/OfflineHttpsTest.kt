package com.clinicsystem.api.https

import com.clinicsystem.api.routes.certificateFingerprint
import com.clinicsystem.api.routes.httpsSetupPage
import com.clinicsystem.core.config.AppConfig
import java.net.InetAddress
import java.net.ServerSocket
import java.security.KeyStore
import java.security.cert.CertPathValidator
import java.security.cert.CertificateFactory
import java.security.cert.PKIXParameters
import java.security.cert.TrustAnchor
import java.security.cert.X509Certificate
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import kotlin.concurrent.thread
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class OfflineHttpsTest {
    private val cleanup = mutableListOf<() -> Unit>()

    @AfterTest
    fun tearDown() = cleanup.forEach { runCatching { it() } }

    private fun sans(cert: X509Certificate): Set<String> = cert.subjectAlternativeNames.map { it[1].toString() }.toSet()

    private fun trustingOnly(ca: X509Certificate): SSLContext {
        val store = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null, null); setCertificateEntry("ca", ca) }
        return SSLContext.getInstance("TLS").apply {
            init(null, TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(store) }.trustManagers, null)
        }
    }

    @Test
    fun `a certificate signed by the local CA validates as a browser would check it`() {
        val caKey = newEcKeyPair()
        val now = java.time.Instant.now()
        val ca = buildCertificate(
            CertificateSpec("Test CA", "Test CA", "Azo", caKey.public, caKey.private, now.minusSeconds(60), now.plusSeconds(86400 * 3650L), isCa = true),
        )
        val leafKey = newEcKeyPair()
        val leaf = buildCertificate(
            CertificateSpec(
                "azo-clinic.local", "Test CA", "Azo", leafKey.public, caKey.private, now.minusSeconds(60), now.plusSeconds(86400 * 397L),
                isCa = false, dnsNames = listOf("azo-clinic.local"), ipAddresses = listOf("192.168.43.1"),
            ),
        )
        assertEquals(setOf("azo-clinic.local", "192.168.43.1"), sans(leaf))
        assertEquals(-1, leaf.basicConstraints)
        assertTrue(ca.basicConstraints >= 0)
        assertEquals(listOf("1.3.6.1.5.5.7.3.1"), leaf.extendedKeyUsage)
        leaf.verify(ca.publicKey)
        ca.verify(ca.publicKey)

        val path = CertificateFactory.getInstance("X.509").generateCertPath(listOf(leaf))
        val params = PKIXParameters(setOf(TrustAnchor(ca, null))).apply { isRevocationEnabled = false }
        CertPathValidator.getInstance("PKIX").validate(path, params)
    }

    @Test
    fun `serves https trusted through the local CA and follows a new address`() {
        val backend = ServerSocket(0, 5, InetAddress.getLoopbackAddress())
        cleanup += { backend.close() }
        thread(isDaemon = true) {
            while (!backend.isClosed) {
                val s = runCatching { backend.accept() }.getOrNull() ?: break
                s.use {
                    val reader = it.getInputStream().bufferedReader(Charsets.ISO_8859_1)
                    generateSequence { reader.readLine() }.takeWhile { line -> line.isNotEmpty() }.toList()
                    it.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                    it.getOutputStream().flush()
                }
            }
        }
        val port = ServerSocket(0).use { it.localPort }
        val dir = kotlin.io.path.createTempDirectory("offline-https").toFile()
        cleanup += { dir.deleteRecursively() }
        val config = AppConfig.load { k -> mapOf("HTTPS_PORT" to "$port", "LOCAL_HTTPS" to "true")[k] }
        var addresses = listOf("192.168.43.1")
        val proxy = TlsProxy(port = port, backendPort = backend.localPort)
        val https = OfflineHttps(config, proxy, dir, lanAddresses = { addresses }, announce = false)
        cleanup += { proxy.stop() }
        proxy.start()
        https.tick()

        val ca = https.caCertificate()
        val status = LocalHttps.status.value
        assertTrue(status is LocalHttpsStatus.Ready && status.needsCaInstall, status.toString())
        assertEquals("https://azo-clinic.local:$port/", status.url)
        assertEquals("https://192.168.43.1:$port/", status.addressUrl)
        assertEquals(LocalHttps.caCertificatePem, pem("CERTIFICATE", ca.encoded))

        fun handshake(): X509Certificate {
            val socket = trustingOnly(ca).socketFactory.createSocket("127.0.0.1", port) as SSLSocket
            return socket.use {
                // Check the name like a browser does: the address must be in the certificate.
                it.sslParameters = it.sslParameters.apply { endpointIdentificationAlgorithm = "HTTPS" }
                it.startHandshake()
                it.outputStream.write("GET / HTTP/1.1\r\nHost: x\r\n\r\n".toByteArray())
                it.outputStream.flush()
                assertTrue(it.inputStream.readBytes().decodeToString().endsWith("ok"))
                it.session.peerCertificates.first() as X509Certificate
            }
        }
        val first = handshake()
        assertTrue("192.168.43.1" in sans(first) && "azo-clinic.local" in sans(first), sans(first).toString())

        // Same addresses: no new certificate.
        https.tick()
        assertEquals(first, handshake())

        // The hotspot came back on another address: a new certificate under the same CA.
        addresses = listOf("192.168.77.1")
        https.tick()
        val second = handshake()
        assertNotEquals(first, second)
        assertTrue("192.168.77.1" in sans(second) && "192.168.43.1" !in sans(second))

        // A restart keeps the CA the devices already trust.
        val again = OfflineHttps(config, TlsProxy(port = 1, backendPort = 1), dir, lanAddresses = { addresses }, announce = false)
        assertEquals(ca, again.caCertificate())

        // A client that does not trust the clinic CA is refused, as an untrusting browser would warn.
        val plain = SSLContext.getInstance("TLS").apply { init(null, null, null) }
        assertFailsWith<javax.net.ssl.SSLException> {
            (plain.socketFactory.createSocket("127.0.0.1", port) as SSLSocket).use { it.startHandshake() }
        }
    }

    @Test
    fun `setup page shows the CA fingerprint and both links`() {
        val key = newEcKeyPair()
        val now = java.time.Instant.now()
        val ca = buildCertificate(CertificateSpec("CA", "CA", null, key.public, key.private, now, now.plusSeconds(3600), isCa = true))
        val caPem = pem("CERTIFICATE", ca.encoded)
        val page = httpsSetupPage(caPem, LocalHttpsStatus.Ready("azo-clinic.local", 8443, "192.168.43.1", now, needsCaInstall = true))
        val expected = java.security.MessageDigest.getInstance("SHA-256").digest(ca.encoded).joinToString(":") { "%02X".format(it) }
        assertEquals(expected, certificateFingerprint(caPem))
        assertTrue(expected in page)
        assertTrue("https://azo-clinic.local:8443/" in page && "https://192.168.43.1:8443/" in page)
        assertTrue("href=\"/ca.crt\"" in page)
    }
}
