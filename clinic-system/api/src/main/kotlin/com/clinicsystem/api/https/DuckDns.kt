package com.clinicsystem.api.https

import java.io.IOException
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.URL
import java.net.URLEncoder

/**
 * DuckDNS's update API (https://www.duckdns.org/spec.jsp): points `<domain>.duckdns.org` at an address and
 * sets or clears its single TXT record, which is also what a DNS-01 challenge for that name reads.
 *
 * A private LAN address (192.168.x.x) is accepted on purpose: the name is only meant to be used inside the
 * clinic, where that address is reachable.
 */
class DuckDns(
    domain: String,
    private val token: String,
    private val baseUrl: String = "https://www.duckdns.org/update",
) {
    /** The sub-domain alone, as the API wants it. */
    val subdomain: String = domain.trim().lowercase().removeSuffix(".").removeSuffix(".duckdns.org")

    val fullName: String get() = "$subdomain.duckdns.org"

    init {
        require(subdomain.isNotEmpty() && subdomain.all { it.isLetterOrDigit() || it == '-' }) {
            "DuckDNS domain must be a single label like 'azoclinic-local', was '$domain'"
        }
    }

    fun updateAddress(ipv4: String) = call("ip" to ipv4)

    fun setTxt(value: String) = call("txt" to value)

    fun clearTxt() = call("txt" to "", "clear" to "true")

    private fun call(vararg params: Pair<String, String>) {
        val query = (listOf("domains" to subdomain, "token" to token, "verbose" to "true") + params)
            .joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        val connection = URL("$baseUrl?$query").openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 15_000
        try {
            val status = connection.responseCode
            val body = (if (status >= 400) connection.errorStream else connection.inputStream)
                ?.use { it.readBytes().decodeToString() }.orEmpty()
            // DuckDNS answers 200 with "OK" or "KO"; KO means a wrong token or a domain not on that account.
            if (status != 200 || !body.trimStart().startsWith("OK")) {
                throw IOException("DuckDNS refused the update (check the domain and token)")
            }
        } finally {
            connection.disconnect()
        }
    }
}

/**
 * This device's address on the clinic network: a private IPv4 on an interface that is up, preferring Wi-Fi /
 * Ethernet names and skipping loopback, VPN/Tailscale (100.64/10) and mobile-data style interfaces.
 */
fun currentLanAddress(): String? {
    val candidates = runCatching { NetworkInterface.getNetworkInterfaces()?.toList().orEmpty() }.getOrDefault(emptyList())
        .filter { runCatching { it.isUp && !it.isLoopback && !it.isVirtual }.getOrDefault(false) }
        .flatMap { nif -> nif.inetAddresses.toList().filterIsInstance<Inet4Address>().map { nif.name to it } }
        .filter { (_, addr) -> addr.isSiteLocalAddress } // 10/8, 172.16/12, 192.168/16
    fun rank(name: String) = when {
        name.startsWith("wlan") || name.startsWith("ap") || name.startsWith("swlan") -> 0
        name.startsWith("eth") || name.startsWith("en") || name.startsWith("wl") -> 1
        name.startsWith("tun") || name.startsWith("tailscale") || name.startsWith("rmnet") -> 9
        else -> 5
    }
    return candidates.sortedBy { rank(it.first) }.firstOrNull { rank(it.first) < 9 }?.second?.hostAddress
}
