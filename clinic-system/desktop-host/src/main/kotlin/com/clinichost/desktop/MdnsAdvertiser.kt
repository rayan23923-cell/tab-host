package com.clinichost.desktop

import java.net.InetAddress
import javax.jmdns.JmDNS
import javax.jmdns.ServiceInfo
import org.slf4j.LoggerFactory

/**
 * Advertises this machine as `clinic-host.local` on the LAN via multicast DNS — the "static DNS"
 * counterpart to [DiscoveryResponder]'s broadcast-and-answer discovery. That responder tells a
 * client the *current* IP each time it asks, which is exactly right for first-time setup, but
 * doesn't help anyone who bookmarked the old IP directly and it changed after a DHCP lease
 * renewal. A fixed `.local` hostname sidesteps that: Windows 10+, macOS, Linux (via Avahi, install
 * required on some distros) and Android all resolve `.local` names on the LAN out of the box.
 *
 * [JmDNS] is a pure-Java mDNS responder (no native Bonjour/Avahi binding needed), and it already
 * handles name collisions itself — if another responder on the LAN has already claimed
 * `clinic-host.local`, JmDNS falls back to `clinic-host-2.local` and so on, so it's safe to just
 * always attempt the plain name rather than pre-checking for a conflict.
 */
object MdnsAdvertiser {
    private const val BASE_HOSTNAME = "clinic-host"
    private val logger = LoggerFactory.getLogger(MdnsAdvertiser::class.java)

    private var jmdns: JmDNS? = null

    fun start(lanAddress: String, serverPort: Int) {
        if (jmdns != null) return
        try {
            val instance = JmDNS.create(InetAddress.getByName(lanAddress), BASE_HOSTNAME)
            instance.registerService(
                ServiceInfo.create("_http._tcp.local.", BASE_HOSTNAME, serverPort, "Clinic Host server"),
            )
            jmdns = instance
            logger.info("mDNS: advertising as {} (falls back to a numbered suffix if that name is taken on this LAN)", instance.hostName)
        } catch (e: Exception) {
            // Purely additive: UDP broadcast discovery (DiscoveryResponder) and manual IP entry
            // both still work without this — same posture as that responder's own failure
            // handling, and the same reasoning (a firewall blocking multicast, a LAN without
            // mDNS support) can affect either one independently of the other.
            logger.debug("mDNS advertiser failed to start: {}", e.message)
        }
    }

    fun stop() {
        jmdns?.close()
        jmdns = null
    }

    /** The stable hostname clients can use instead of an IP that may change after a DHCP lease
     * renewal — best-effort, see [start]'s own fallback note; not guaranteed to be resolvable if
     * mDNS is blocked on this LAN. */
    val hostname: String get() = "$BASE_HOSTNAME.local"
}
