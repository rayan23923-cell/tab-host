package com.clinicsystem.api.plugins

import io.ktor.server.application.ApplicationCall

/**
 * The address of the real caller, for rate limiting, the connected-clients list and audit entries.
 *
 * When the server is reached from the internet, the requests come through the cloud server's HTTPS front end and
 * an outgoing tunnel that this device opened itself, so every one of them arrives from this device's own
 * loopback address (127.0.0.1) and the real caller is only in `X-Forwarded-For`. Without this, all internet users
 * would share one login rate-limit bucket: one attacker could lock everyone out, and the per-address
 * brute-force protection would protect nothing.
 *
 * The header is trusted only when the direct peer is loopback, i.e. something running on this device (the
 * tunnel). A caller on the LAN or the internet connects from its own address and cannot spoof it. The front end
 * (Caddy) overwrites any `X-Forwarded-For` the client sent with the address it actually saw.
 */
fun ApplicationCall.clientAddress(): String =
    resolveClientAddress(peer = request.local.remoteHost, forwardedFor = request.headers["X-Forwarded-For"])

internal fun resolveClientAddress(peer: String, forwardedFor: String?): String {
    if (!isLoopbackAddress(peer)) return peer
    val first = forwardedFor?.substringBefore(',')?.trim().orEmpty()
    return if (isIpAddressLiteral(first)) first else peer
}

internal fun isLoopbackAddress(host: String): Boolean =
    host == "localhost" || host == "::1" || host == "0:0:0:0:0:0:0:1" || host.startsWith("127.")

/** Only something that looks like an IPv4/IPv6 literal is accepted, so junk never ends up in a rate-limit key or a log. */
internal fun isIpAddressLiteral(s: String): Boolean {
    if (s.length !in 2..45) return false
    if (!s.all { it.isDigit() || it in 'a'..'f' || it in 'A'..'F' || it == '.' || it == ':' }) return false
    return if (':' in s) s.count { it == ':' } >= 2 else s.count { it == '.' } == 3 && s.split('.').all { p -> p.toIntOrNull()?.let { it in 0..255 } == true }
}
