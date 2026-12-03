package com.clinichost.app.service

import android.content.Context
import android.os.Build
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * Answers "where is the clinic server?" broadcasts from the Flutter clinic-app, the same way a
 * Mikrotik router answers Winbox's neighbor-discovery broadcast — so a doctor connecting a new
 * phone never has to type an IP address or even scan a QR code, as long as it's on the same
 * Wi-Fi network. Purely additive: the QR code and manual IP entry both still work if a device
 * is on a different subnet (e.g. joined through the hotspot) where UDP broadcast can't reach.
 */
object DiscoveryResponder {
    const val DISCOVERY_PORT = 47811
    private const val REQUEST_MAGIC = "CLINIC_HOST_DISCOVER_V1"
    private const val TAG = "DiscoveryResponder"

    private var job: Job? = null
    private var socket: DatagramSocket? = null

    fun start(context: Context, serverPort: Int) {
        if (job != null) return
        job = CoroutineScope(Dispatchers.IO).launch {
            try {
                val sock = DatagramSocket(null).apply {
                    reuseAddress = true
                    bind(java.net.InetSocketAddress(DISCOVERY_PORT))
                }
                socket = sock
                val buffer = ByteArray(512)
                val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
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
                android.util.Log.d(TAG, "Discovery responder stopped: ${e.message}")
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
