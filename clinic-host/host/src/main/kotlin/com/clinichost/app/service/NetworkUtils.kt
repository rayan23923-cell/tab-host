package com.clinichost.app.service

import java.net.Inet4Address
import java.net.NetworkInterface

/** Every non-loopback IPv4 address this device currently has — usually just the Wi-Fi one, but
 * listing all of them is cheap and avoids guessing which interface is "the" LAN link. */
object NetworkUtils {
    fun currentLanAddresses(): List<String> = runCatching {
        NetworkInterface.getNetworkInterfaces().asSequence()
            .filter { it.isUp && !it.isLoopback }
            .flatMap { it.inetAddresses.asSequence() }
            .filterIsInstance<Inet4Address>()
            .map { it.hostAddress ?: "" }
            .filter { it.isNotBlank() }
            .toList()
    }.getOrDefault(emptyList())
}

/**
 * The address this device has on its own hotspot, so a QR code for "open the system" works for a phone that just
 * joined it. Android names the hotspot interface ap0/swlan0/softap0 (or wlan1 on some phones); when none matches,
 * the last address is the best guess because the hotspot comes up after the Wi-Fi link.
 */
fun NetworkUtils.hotspotAddress(): String? = runCatching {
    val byName = NetworkInterface.getNetworkInterfaces().asSequence()
        .filter { it.isUp && !it.isLoopback }
        .filter { n -> listOf("ap", "swlan", "softap", "wlan1", "wifi_ap").any { n.name.startsWith(it) } }
        .flatMap { it.inetAddresses.asSequence() }
        .filterIsInstance<Inet4Address>()
        .mapNotNull { it.hostAddress }
        .firstOrNull()
    byName ?: currentLanAddresses().lastOrNull()
}.getOrNull()

/**
 * The address on a hotspot interface only (no fallback), used to notice that the phone's own hotspot, turned on
 * from Android's settings rather than by this app, is up so the server can be reached on it.
 */
fun NetworkUtils.systemHotspotAddress(): String? = runCatching {
    NetworkInterface.getNetworkInterfaces().asSequence()
        .filter { it.isUp && !it.isLoopback }
        .filter { n -> listOf("ap", "swlan", "softap", "wlan1", "wifi_ap").any { n.name.startsWith(it) } }
        .flatMap { it.inetAddresses.asSequence() }
        .filterIsInstance<Inet4Address>()
        .mapNotNull { it.hostAddress }
        .firstOrNull()
}.getOrNull()
