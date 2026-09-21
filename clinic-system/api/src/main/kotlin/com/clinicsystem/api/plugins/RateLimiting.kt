package com.clinicsystem.api.plugins

import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.plugins.ratelimit.RateLimit
import io.ktor.server.plugins.ratelimit.RateLimitName
import kotlin.time.Duration.Companion.minutes

val AUTH_RATE_LIMIT = RateLimitName("auth")

/** Caps login/refresh/logout attempts per source IP, guarding against brute-force password guessing. */
fun Application.configureRateLimiting(limitPerMinute: Int) {
    install(RateLimit) {
        register(AUTH_RATE_LIMIT) {
            rateLimiter(limit = limitPerMinute, refillPeriod = 1.minutes)
            // Per real caller, not per connection peer: behind the public proxy the peer is always the proxy.
            requestKey { call -> call.clientAddress() }
        }
    }
}
