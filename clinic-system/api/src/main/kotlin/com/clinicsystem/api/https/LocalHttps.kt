package com.clinicsystem.api.https

import com.clinicsystem.core.config.AppConfig
import java.io.File
import java.time.Duration
import java.time.Instant
import kotlin.concurrent.thread
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("LocalHttps")

/** What the server app's screen shows about HTTPS. */
sealed interface LocalHttpsStatus {
    /** No DuckDNS domain/token configured. */
    data object Off : LocalHttpsStatus

    data class Working(val step: String) : LocalHttpsStatus

    /** Serving `https://[name]:[port]/`, currently pointed at [address]. */
    data class Ready(
        val name: String,
        val port: Int,
        val address: String?,
        val expires: Instant,
        /** True for the offline mode: each device must trust the clinic's own CA once (`/https-setup`). */
        val needsCaInstall: Boolean = false,
    ) : LocalHttpsStatus {
        val url: String get() = if (port == 443) "https://$name/" else "https://$name:$port/"

        /** The same server by number, for devices that cannot resolve [name]. */
        val addressUrl: String? get() = address?.let { if (port == 443) "https://$it/" else "https://$it:$port/" }
    }

    data class Problem(val message: String, val retryAt: Instant?) : LocalHttpsStatus
}

/** One way of serving HTTPS in front of the clinic server. */
interface HttpsService {
    fun start()
    fun stop()
}

/**
 * A fixed name and a real certificate for the clinic server, all on the server device itself:
 *
 * 1. keeps `<domain>.duckdns.org` pointed at this device's LAN address (re-checked every few minutes, so a
 *    new DHCP address is followed),
 * 2. gets a Let's Encrypt certificate for that name through a DNS-01 challenge (the TXT record also goes
 *    through DuckDNS, so nothing has to be reachable from the internet), renews it 30 days before it expires,
 * 3. serves HTTPS on [AppConfig.httpsPort] with it ([TlsProxy]).
 *
 * Internet is needed only for the DuckDNS updates and the certificate itself; the clinic's traffic stays on
 * the LAN. A certificate already on disk is served straight away, so a restart without internet still works.
 */
class LocalHttps internal constructor(
    private val config: AppConfig,
    private val duckDns: DuckDns,
    private val proxy: TlsProxy,
    private val dir: File,
    private val lanAddress: () -> String? = ::currentLanAddress,
    private val acmeFactory: (accountKey: java.security.KeyPair) -> AcmeClient = { key ->
        AcmeClient(config.acmeDirectoryUrl, key, duckDns::setTxt, duckDns::clearTxt)
    },
) : HttpsService {
    @Volatile private var running = false
    private var worker: Thread? = null
    private var lastAddress: String? = null
    private var expires: Instant? = null
    private var nextCertAttempt: Instant = Instant.EPOCH
    private var certBackoff: Duration = Duration.ofMinutes(30)

    private val accountFile = File(dir, "acme-account.pem")
    private val certFile = File(dir, "certificate.pem")
    private val keyFile = File(dir, "certificate-key.pem")

    override fun start() {
        running = true
        dir.mkdirs()
        loadExistingCertificate()
        proxy.start()
        worker = thread(name = "local-https", isDaemon = true) { loop() }
    }

    override fun stop() {
        running = false
        worker?.interrupt()
        proxy.stop()
    }

    private fun loop() {
        while (running) {
            try {
                tick()
            } catch (e: InterruptedException) {
                return
            } catch (e: Exception) {
                logger.warn("HTTPS maintenance failed: {}", e.message)
                publish(LocalHttpsStatus.Problem(e.message ?: e.javaClass.simpleName, Instant.now().plus(CHECK_INTERVAL)))
            }
            try {
                Thread.sleep(CHECK_INTERVAL.toMillis())
            } catch (e: InterruptedException) {
                return
            }
        }
    }

    internal fun tick() {
        val address = lanAddress()
        if (address != null && address != lastAddress) {
            publish(LocalHttpsStatus.Working("Pointing ${duckDns.fullName} at $address"))
            duckDns.updateAddress(address)
            lastAddress = address
            logger.info("DuckDNS {} -> {}", duckDns.fullName, address)
        }

        val now = Instant.now()
        val needsCert = expires?.let { Duration.between(now, it) < RENEW_BEFORE } ?: true
        if (needsCert && !now.isBefore(nextCertAttempt)) {
            try {
                publish(LocalHttpsStatus.Working("Getting a certificate for ${duckDns.fullName}"))
                obtainCertificate()
                certBackoff = Duration.ofMinutes(30)
            } catch (e: Exception) {
                nextCertAttempt = now.plus(certBackoff)
                certBackoff = minOf(certBackoff.multipliedBy(2), Duration.ofHours(12))
                logger.warn("Certificate for {} failed: {}", duckDns.fullName, e.message)
                // An older certificate that still works keeps being served meanwhile.
                if (expires == null || expires!!.isBefore(now)) {
                    publish(LocalHttpsStatus.Problem("Certificate not obtained yet: ${e.message}", nextCertAttempt))
                    return
                }
            }
        }
        expires?.let { publish(LocalHttpsStatus.Ready(duckDns.fullName, config.httpsPort, lastAddress, it)) }
    }

    private fun obtainCertificate() {
        val accountKey = if (accountFile.isFile) readEcKeyPair(accountFile.readText()) else newEcKeyPair().also {
            accountFile.writeText(writeEcKeyPair(it))
        }
        val (chainPem, certKey) = acmeFactory(accountKey).obtainCertificate(duckDns.fullName)
        keyFile.writeText(writeEcKeyPair(certKey))
        certFile.writeText(chainPem)
        install(chainPem, certKey.private)
        logger.info("Certificate for {} installed, valid until {}", duckDns.fullName, expires)
    }

    private fun loadExistingCertificate() {
        if (!certFile.isFile || !keyFile.isFile) return
        runCatching {
            val chain = certFile.readText()
            val cert = readCertificateChain(chain).first()
            // A certificate for another name (the domain was changed) is useless; get a new one.
            if (!cert.subjectX500Principal.name.contains(duckDns.fullName, ignoreCase = true)) return
            install(chain, readEcKeyPair(keyFile.readText()).private)
        }.onFailure { logger.warn("Stored certificate unreadable, will get a new one: {}", it.message) }
    }

    private fun install(chainPem: String, key: java.security.PrivateKey) {
        val chain = readCertificateChain(chainPem)
        proxy.updateCertificate(chain, key)
        expires = chain.first().notAfter.toInstant()
    }

    companion object {
        private val CHECK_INTERVAL: Duration = Duration.ofMinutes(5)
        private val RENEW_BEFORE: Duration = Duration.ofDays(30)

        private val mutableStatus = MutableStateFlow<LocalHttpsStatus>(LocalHttpsStatus.Off)

        /** Live state for the host app's UI. */
        val status: StateFlow<LocalHttpsStatus> = mutableStatus.asStateFlow()

        internal fun publish(value: LocalHttpsStatus) {
            mutableStatus.value = value
        }

        /** PEM of the clinic's own CA while the offline mode runs; served at `/ca.crt` for devices to install. */
        @Volatile var caCertificatePem: String? = null
            internal set

        /**
         * Starts HTTPS for [config] if it is configured, else reports [LocalHttpsStatus.Off] and returns null.
         * DuckDNS + Let's Encrypt when a domain and token are set (needs internet now and then), otherwise the
         * offline mode with the clinic's own CA when [AppConfig.localHttpsEnabled].
         */
        fun startIfConfigured(config: AppConfig): HttpsService? {
            caCertificatePem = null
            if (!config.httpsEnabled) {
                publish(LocalHttpsStatus.Off)
                return null
            }
            val dir = File(config.tlsDir ?: File(File(config.databasePath).absoluteFile.parentFile, "tls").path)
            val proxy = TlsProxy(port = config.httpsPort, backendPort = config.serverPort)
            if (!config.duckDnsHttpsEnabled) {
                publish(LocalHttpsStatus.Working("Preparing the clinic certificate"))
                return OfflineHttps(config = config, proxy = proxy, dir = File(dir, "offline")).also { it.start() }
            }
            return LocalHttps(
                config = config,
                duckDns = DuckDns(config.duckDnsDomain!!, config.duckDnsToken!!),
                proxy = proxy,
                dir = dir,
            ).also { it.start() }
        }
    }
}

private fun publish(value: LocalHttpsStatus) = LocalHttps.publish(value)
