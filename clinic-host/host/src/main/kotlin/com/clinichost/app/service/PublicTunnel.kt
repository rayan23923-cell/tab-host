package com.clinichost.app.service

import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Where the tablet dials out to. The clinic server itself never listens on the internet: this device opens
 * one outgoing SSH connection to the cloud server and asks it to forward its loopback port [remotePort] back
 * here to [localPort]. The cloud server's HTTPS front end then reaches the clinic API through that port.
 *
 * Because the tablet is the one connecting, no router setting, public IP, NAT traversal or Tailscale is needed,
 * and with no internet the tunnel is simply down while the local network keeps working as before.
 */
data class TunnelConfig(
    val host: String,
    val port: Int = 22,
    val user: String,
    /** PEM private key (an unencrypted ECDSA key made for this purpose; kept in the Keystore-encrypted store). */
    val privateKeyPem: String,
    /** One known_hosts line for the cloud server (`host algo base64`), pinned so a fake server cannot take its place. */
    val hostKeyLine: String,
    val remotePort: Int = DEFAULT_REMOTE_PORT,
    val localPort: Int,
) {
    companion object {
        const val DEFAULT_REMOTE_PORT = 18080
    }
}

sealed interface TunnelStatus {
    /** Switched off, or not configured. */
    data object Off : TunnelStatus

    data object Connecting : TunnelStatus

    data class Connected(val since: Instant) : TunnelStatus

    /** Not connected (no internet, server unreachable, refused...); trying again in [retryInSeconds]. */
    data class Waiting(val reason: String, val retryInSeconds: Int) : TunnelStatus
}

/** One live connection to the cloud server. */
interface TunnelSession {
    val isAlive: Boolean
    fun close()
}

/** Opens a [TunnelSession]; blocking, throws when it cannot connect. Real one: [JschTunnelConnector]. */
fun interface TunnelConnector {
    fun connect(config: TunnelConfig): TunnelSession
}

/**
 * Keeps the tunnel up for as long as it is started: connects, watches the connection, and reconnects with a
 * growing delay (5 s up to 60 s) when it drops or cannot be made. [retryNow] skips the wait, for example when
 * the phone/tablet just got a network.
 */
class PublicTunnel(
    private val scope: CoroutineScope,
    private val connector: TunnelConnector,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val aliveCheckMs: Long = 5_000,
    private val backoffMs: List<Long> = listOf(5_000, 10_000, 20_000, 40_000, 60_000),
) {
    private val mutableStatus = MutableStateFlow<TunnelStatus>(TunnelStatus.Off)
    val status: StateFlow<TunnelStatus> = mutableStatus.asStateFlow()

    private var job: Job? = null
    private val wake = Channel<Unit>(Channel.CONFLATED)

    fun start(config: TunnelConfig) {
        if (job?.isActive == true) return
        job = scope.launch { keepConnected(config) }
    }

    fun stop() {
        job?.cancel()
        job = null
        mutableStatus.value = TunnelStatus.Off
    }

    /** Ends the current wait and tries to connect straight away. */
    fun retryNow() {
        wake.trySend(Unit)
    }

    private suspend fun keepConnected(config: TunnelConfig) {
        var failures = 0
        while (true) {
            mutableStatus.value = TunnelStatus.Connecting
            var session: TunnelSession? = null
            var problem: String? = null
            try {
                session = withContext(ioDispatcher) { connector.connect(config) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                problem = e.message?.takeIf { it.isNotBlank() } ?: e.javaClass.simpleName
            }

            if (session != null) {
                failures = 0
                mutableStatus.value = TunnelStatus.Connected(Instant.now())
                try {
                    while (session.isAlive) delay(aliveCheckMs)
                    problem = "connection lost"
                } finally {
                    withContext(NonCancellable + ioDispatcher) { runCatching { session.close() } }
                }
            } else {
                failures++
            }

            val waitMs = backoffMs[minOf(maxOf(failures, 1), backoffMs.size) - 1]
            mutableStatus.value = TunnelStatus.Waiting(problem ?: "unknown", (waitMs / 1000).toInt())
            withTimeoutOrNull(waitMs) { wake.receive() }
        }
    }
}
