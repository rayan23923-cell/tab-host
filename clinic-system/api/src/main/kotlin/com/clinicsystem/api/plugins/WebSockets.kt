package com.clinicsystem.api.plugins

import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.websocket.WebSockets
import java.time.Duration

/**
 * Backs the real-time push channel (see `realtime/RealtimeHub.kt`) clients keep open for as long
 * as the app is running, so a message or alert lands instantly instead of waiting for the next
 * poll. A short ping period lets a dead connection (Wi-Fi dropped, app killed) get noticed and
 * cleaned out of [com.clinicsystem.api.realtime.RealtimeHub] quickly rather than lingering.
 */
fun Application.configureWebSockets() {
    install(WebSockets) {
        pingPeriodMillis = Duration.ofSeconds(20).toMillis()
        timeoutMillis = Duration.ofSeconds(30).toMillis()
    }
}
