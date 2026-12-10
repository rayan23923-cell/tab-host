package com.clinicsystem.api.routes

import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.realtime.RealtimeHub
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.api.realtime.sendNotification
import io.ktor.http.HttpHeaders
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.post
import kotlinx.serialization.Serializable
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
@Serializable
data class SendNotificationRequest(
    val title: String,
    val body: String = "",
    val kind: String? = null,
    /** Null/empty = every device of the clinic; otherwise only these users' devices. */
    val userIds: List<String>? = null,
)

@Serializable
data class SendNotificationResponse(val delivered: Int, val connected: Int)

fun Route.realtimeRoutes(clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    /**
     * Lets the server (and any staff device, e.g. an admin) push a notification to the clinic's
     * open devices — the app on phones/PCs and the browser version alike — over the same realtime
     * socket. Notifications are live only: a device that's offline right now doesn't get it later.
     */
    post("/api/v1/clinics/{clinicId}/notifications") {
        val principal = call.authenticate(jwtService)
        val account = clinicUsers.findById(principal.userId)
            ?: throw AppException.Unauthorized(message = "Account no longer exists")
        if (!account.isActive) {
            throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
        }
        val clinicId = call.parameters["clinicId"]
            ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")
        call.requireClinicAccess(account, clinicId)
        val request = call.receive<SendNotificationRequest>()
        val title = request.title.trim()
        if (title.isEmpty()) {
            throw AppException.Validation(code = "INVALID_TITLE", message = "Notification title must not be blank")
        }
        val delivered = sendNotification(
            clinicId = clinicId,
            title = title.take(200),
            body = request.body.trim().take(2000),
            kind = request.kind,
            targetUserIds = request.userIds,
            sourceUserId = account.id,
        )
        call.respond(SendNotificationResponse(delivered = delivered, connected = RealtimeHub.countConnected(clinicId)))
    }

    webSocket("/api/v1/clinics/{clinicId}/realtime") {
        val clinicId = call.parameters["clinicId"]
        if (clinicId == null) {
            close(CloseReason(CloseReason.Codes.VIOLATED_POLICY, "Missing clinicId"))
            return@webSocket
        }

        val user = try {
            // Browsers can't put an Authorization header on a WebSocket handshake, so the web
            // build passes its access token as `?token=` instead (only the path is logged — see
            // Logging.kt — so the token never reaches a log file).
            val queryToken = call.request.queryParameters["token"]
            val principal = if (call.request.headers[HttpHeaders.Authorization] == null && !queryToken.isNullOrBlank()) {
                jwtService.verifyAccessToken(queryToken)
                    ?: throw AppException.Unauthorized(message = "Access token is invalid or expired")
            } else {
                call.authenticate(jwtService)
            }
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
