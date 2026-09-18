package com.clinichost.desktop

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.slf4j.LoggerFactory

/**
 * Answers "where is the clinic server?" broadcasts from the Flutter clinic-app — the exact same
 * wire protocol as clinic-host's Android `DiscoveryResponder` (port 47811, the
 * `CLINIC_HOST_DISCOVER_V1` magic string, the same `{"service":"clinic-host",...}` JSON reply),
 * so a Windows-hosted server is discovered by existing clients with zero changes on their side.
 * Purely additive: manual IP entry and QR-code scanning in the client both still work if this
 * never gets called (e.g. a firewall blocking UDP broadcast).
 */
object DiscoveryResponder {
    private const val DISCOVERY_PORT = 47811
    private const val REQUEST_MAGIC = "CLINIC_HOST_DISCOVER_V1"
    private val logger = LoggerFactory.getLogger(DiscoveryResponder::class.java)

    private var job: Job? = null
    private var socket: DatagramSocket? = null

    fun start(serverPort: Int) {
        if (job != null) return
        job = CoroutineScope(Dispatchers.IO).launch {
            try {
                val sock = DatagramSocket(null).apply {
                    reuseAddress = true
                    bind(InetSocketAddress(DISCOVERY_PORT))
                }
                socket = sock
                val buffer = ByteArray(512)
                val deviceName = System.getenv("COMPUTERNAME")
                    ?: runCatching { InetAddress.getLocalHost().hostName }.getOrDefault("Clinic Host PC")
                while (true) {
                    val packet = DatagramPacket(buffer, buffer.size)
                    sock.receive(packet) // blocks this coroutine's IO thread until a request arrives
                    val text = String(packet.data, 0, packet.length, Charsets.UTF_8)
                    if (text != REQUEST_MAGIC) continue
                    val address = NetworkUtils.currentLanAddresses().firstOrNull() ?: continue
                    val reply = """{"service":"clinic-host","name":"$deviceName","ip":"$address","port":$serverPort}"""
                        .toByteArray(Charsets.UTF_8)
                    sock.send(DatagramPacket(reply, reply.size, packet.address, packet.port))
                }
            } catch (e: Exception) {
                // Socket closed by stop(), or a transient network error — either way there's
                // nothing to recover into; discovery is a convenience, not the server itself.
                logger.debug("Discovery responder stopped: {}", e.message)
            }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
        socket?.close()
        socket = null
    }
}
