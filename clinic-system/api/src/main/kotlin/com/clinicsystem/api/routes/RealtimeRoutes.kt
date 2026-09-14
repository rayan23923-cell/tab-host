package com.clinicsystem.api.routes

import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.realtime.RealtimeHub
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.server.routing.Route
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.close
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("RealtimeRoutes")

/**
 * One long-lived WebSocket per connected client, used to push [RealtimeHub] events (new messages
 * today; a natural home for other live updates later) the moment they happen. Ktor's normal
 * [AppException] → HTTP-error path (`ErrorHandling.kt`) doesn't apply once a connection has
 * upgraded to a WebSocket, so auth failures here are reported as a WebSocket close instead of an
 * HTTP status.
 */
fun Route.realtimeRoutes(clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    webSocket("/api/v1/clinics/{clinicId}/realtime") {
        val clinicId = call.parameters["clinicId"]
        if (clinicId == null) {
            close(CloseReason(CloseReason.Codes.VIOLATED_POLICY, "Missing clinicId"))
            return@webSocket
        }

        val user = try {
            val principal = call.authenticate(jwtService)
            val account = clinicUsers.findById(principal.userId)
                ?: throw AppException.Unauthorized(message = "Account no longer exists")
            if (!account.isActive) {
                throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
            }
            call.requireClinicAccess(account, clinicId)
            account
        } catch (e: AppException) {
            close(CloseReason(CloseReason.Codes.VIOLATED_POLICY, e.message))
            return@webSocket
        }

        val connection = RealtimeHub.register(clinicId, user.id, this)
        logger.info(
            "Realtime client connected: clinic={} user={} ({} now connected)",
            clinicId,
            user.id,
            RealtimeHub.countConnected(clinicId),
        )
        try {
            // Clients don't send anything meaningful today; this loop's only job is to suspend
            // until the socket closes (client gone, network dropped, ping timeout) so `finally`
            // below can unregister it — without it the connection would never be cleaned up.
            for (frame in incoming) {
                // no-op
            }
        } catch (e: Exception) {
            logger.debug("Realtime connection for clinic={} user={} ended: {}", clinicId, user.id, e.toString())
        } finally {
            RealtimeHub.unregister(clinicId, connection)
        }
    }
}
