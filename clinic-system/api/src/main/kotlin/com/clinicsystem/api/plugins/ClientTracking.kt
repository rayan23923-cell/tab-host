package com.clinicsystem.api.plugins

import com.clinicsystem.core.monitoring.ConnectedClientsTracker
import io.ktor.server.application.Application
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call

/** Feeds [ConnectedClientsTracker] from every request this server handles. */
fun Application.configureConnectedClientsTracking() {
    intercept(ApplicationCallPipeline.Monitoring) {
        ConnectedClientsTracker.recordSeen(call.request.local.remoteHost)
    }
}
