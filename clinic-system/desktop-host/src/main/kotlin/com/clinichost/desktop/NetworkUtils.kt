package com.clinichost.desktop

import java.net.Inet4Address
import java.net.NetworkInterface

/** Every non-loopback IPv4 address this machine currently has — usually just the Wi-Fi/Ethernet
 * one, but listing all of them is cheap and avoids guessing which interface is "the" LAN link.
 * A line-for-line match of clinic-host's Android `NetworkUtils` (pure `java.net`, no Android
 * dependency there either) — duplicated rather than shared because clinic-host and this module
 * live in separate Gradle builds with no common non-server module between them. */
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
