package com.clinicsystem.api.https

import com.clinicsystem.core.config.AppConfig
import java.io.File
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import java.security.KeyPair
import java.security.cert.X509Certificate
import java.time.Duration
import java.time.Instant
import javax.jmdns.JmDNS
import kotlin.concurrent.thread
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("OfflineHttps")

/**
 * HTTPS for a clinic network with no internet at all.
 *
 * - The server creates its own certificate authority once ("Azo Clinic local CA", 10 years). Each device trusts
 *   it after a one-time install from `http://<server>:8080/https-setup` (see WebUiRoutes / HttpsSetupRoutes).
 * - It signs a server certificate for `<name>.local` plus every LAN address it currently has, and re-signs it
 *   whenever those addresses change or it nears expiry (checked every 30 seconds), so `https://192.168.1.240:8443` keeps working after a
 *   new DHCP address without touching the devices again.
 * - It announces `<name>.local` over mDNS, so devices that resolve `.local` (Windows, iPhone, Mac, most
 *   Android browsers) can use the name instead of the address.
 */
class OfflineHttps internal constructor(
    private val config: AppConfig,
    private val proxy: TlsProxy,
    private val dir: File,
    private val lanAddresses: () -> List<String> = ::currentLanAddresses,
    private val announce: Boolean = true,
) : HttpsService {
    @Volatile private var running = false
    private var worker: Thread? = null
    private var issuedFor: List<String> = emptyList()
    private var expires: Instant? = null
    private var mdns: JmDNS? = null
    private var mdnsAddress: String? = null
    private var ca: Pair<X509Certificate, KeyPair>? = null

    private val caFile = File(dir, "local-ca.pem")
    private val caKeyFile = File(dir, "local-ca-key.pem")
    private val name: String get() = "${config.localHostName}.local"

    override fun start() {
        running = true
        dir.mkdirs()
        proxy.start()
        worker = thread(name = "offline-https", isDaemon = true) {
            while (running) {
                try {
                    tick()
                } catch (e: Exception) {
                    logger.warn("Offline HTTPS maintenance failed: {}", e.message)
                    LocalHttps.publish(LocalHttpsStatus.Problem(e.message ?: e.javaClass.simpleName, Instant.now().plus(CHECK_INTERVAL)))
                }
                try {
                    Thread.sleep(CHECK_INTERVAL.toMillis())
                } catch (e: InterruptedException) {
                    break
                }
            }
        }
    }

    override fun stop() {
        running = false
        worker?.interrupt()
        runCatching { mdns?.close() }
        mdns = null
        proxy.stop()
    }

    /** The CA certificate devices install; created on first use. */
    fun caCertificate(): X509Certificate = loadOrCreateCa().first

    internal fun tick() {
        val (caCert, caKey) = loadOrCreateCa()
        LocalHttps.caCertificatePem = pem("CERTIFICATE", caCert.encoded)

        val addresses = lanAddresses().sorted()
        val now = Instant.now()
        val stale = expires?.let { Duration.between(now, it) < RENEW_BEFORE } ?: true
        if (stale || addresses != issuedFor) {
            val serverKey = newEcKeyPair()
            val cert = buildCertificate(
                CertificateSpec(
                    subjectCn = name,
                    issuerCn = CA_NAME,
                    organization = ORGANIZATION,
                    subjectPublicKey = serverKey.public,
                    signingKey = caKey.private,
                    notBefore = now.minus(Duration.ofHours(1)),
                    // Browsers reject leaf certificates valid for more than 398 days even from a private CA (Apple).
                    notAfter = now.plus(SERVER_VALIDITY),
                    isCa = false,
                    dnsNames = listOf(name, "localhost"),
                    ipAddresses = addresses + "127.0.0.1",
                ),
            )
            proxy.updateCertificate(listOf(cert, caCert), serverKey.private)
            issuedFor = addresses
            expires = cert.notAfter.toInstant()
            logger.info("Local HTTPS certificate issued for {} and {}", name, addresses)
        }

        if (announce) announceName(addresses.firstOrNull())

        LocalHttps.publish(
            LocalHttpsStatus.Ready(
                name = name,
                port = config.httpsPort,
                address = addresses.firstOrNull(),
                expires = expires!!,
                needsCaInstall = true,
            ),
        )
    }

    private fun announceName(address: String?) {
        if (address == null || address == mdnsAddress) return
        runCatching { mdns?.close() }
        mdns = runCatching { JmDNS.create(InetAddress.getByName(address), config.localHostName) }
            .onFailure { logger.warn("mDNS announcement failed: {}", it.message) }
            .getOrNull()
        mdnsAddress = if (mdns != null) address else null
    }

    @Synchronized
    private fun loadOrCreateCa(): Pair<X509Certificate, KeyPair> = ca ?: readOrCreateCa().also { ca = it }

    private fun readOrCreateCa(): Pair<X509Certificate, KeyPair> {
        if (caFile.isFile && caKeyFile.isFile) {
            runCatching {
                return readCertificateChain(caFile.readText()).first() to readEcKeyPair(caKeyFile.readText())
            }.onFailure { logger.warn("Local CA unreadable, making a new one: {}", it.message) }
        }
        val key = newEcKeyPair()
        val now = Instant.now()
        val cert = buildCertificate(
            CertificateSpec(
                subjectCn = CA_NAME,
                issuerCn = CA_NAME,
                organization = ORGANIZATION,
                subjectPublicKey = key.public,
                signingKey = key.private,
                notBefore = now.minus(Duration.ofHours(1)),
                notAfter = now.plus(Duration.ofDays(3650)),
                isCa = true,
            ),
        )
        caKeyFile.writeText(writeEcKeyPair(key))
        caFile.writeText(pem("CERTIFICATE", cert.encoded))
        logger.info("Local certificate authority created")
        return cert to key
    }

    companion object {
        const val CA_NAME = "Azo Clinic local CA"
        private const val ORGANIZATION = "Azo Clinic"
        private val CHECK_INTERVAL: Duration = Duration.ofSeconds(30)
        private val RENEW_BEFORE: Duration = Duration.ofDays(30)
        private val SERVER_VALIDITY: Duration = Duration.ofDays(397)
    }
}

/** Every private IPv4 this device has on the clinic network (Wi-Fi, Ethernet, its own hotspot). */
fun currentLanAddresses(): List<String> =
    runCatching { NetworkInterface.getNetworkInterfaces()?.toList().orEmpty() }.getOrDefault(emptyList())
        .filter { runCatching { it.isUp && !it.isLoopback }.getOrDefault(false) }
        .filterNot { it.name.startsWith("tun") || it.name.startsWith("tailscale") || it.name.startsWith("rmnet") }
        .flatMap { it.inetAddresses.toList() }
        .filterIsInstance<Inet4Address>()
        .filter { it.isSiteLocalAddress }
        .mapNotNull { it.hostAddress }
        .distinct()
