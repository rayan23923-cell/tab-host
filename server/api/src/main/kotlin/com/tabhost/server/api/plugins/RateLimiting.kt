package com.tabhost.server.api.plugins

import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.plugins.ratelimit.RateLimit
import io.ktor.server.plugins.ratelimit.RateLimitName
import kotlin.time.Duration.Companion.minutes

val AUTH_RATE_LIMIT = RateLimitName("auth")

/**
 * Caps login/refresh/logout attempts per source IP. This guards the server against brute-force
 * password guessing, not clinic staff on a normal LAN — [limitPerMinute] should stay generous
 * enough that a real device retrying after a Wi-Fi hiccup is never the one that trips it.
 */
fun Application.configureRateLimiting(limitPerMinute: Int) {
    install(RateLimit) {
        register(AUTH_RATE_LIMIT) {
            rateLimiter(limit = limitPerMinute, refillPeriod = 1.minutes)
        }
    }
}
