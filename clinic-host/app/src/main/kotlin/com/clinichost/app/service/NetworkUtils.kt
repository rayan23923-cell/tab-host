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
