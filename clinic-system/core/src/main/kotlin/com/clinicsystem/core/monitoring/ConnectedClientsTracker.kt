package com.clinicsystem.core.monitoring

import java.time.Duration
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

/**
 * Tracks the most recent time each client IP address made a request, so a host UI (e.g.
 * clinic-host's dashboard) can show how many devices are actively using this server without
 * clinic-system needing to know anything about who is asking or why.
 */
object ConnectedClientsTracker {
    private val lastSeen = ConcurrentHashMap<String, Instant>()

    fun recordSeen(remoteAddress: String) {
        lastSeen[remoteAddress] = Instant.now()
    }

    fun countSeenWithin(window: Duration): Int {
        val cutoff = Instant.now().minus(window)
        lastSeen.values.removeIf { it.isBefore(cutoff) }
        return lastSeen.size
    }
}
