package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.MessageResponse
import com.clinicsystem.api.dto.SendMessageRequest
import com.clinicsystem.api.dto.StaffDirectoryEntryResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.realtime.RealtimeEvent
import com.clinicsystem.api.realtime.RealtimeHub
import com.clinicsystem.api.realtime.realtimeJson
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.messaging.Message
import com.clinicsystem.messaging.MessageService
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route

/**
 * Matches this codebase's convention of one feature-code permission per domain (see e.g. `notes`
 * on [com.clinicsystem.api.routes.notesRoutes]) — an admin decides which roles can message each
 * other from the same Role Templates screen that grants every other feature.
 */
private const val PERMISSION_MESSAGES = "messages"

fun Route.messagingRoutes(messages: MessageService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/messages") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(messages.listVisibleTo(clinicId, caller.id).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<SendMessageRequest>()

            if (request.recipientId != null) {
                val recipient = clinicUsers.findById(request.recipientId)
                if (recipient == null || recipient.clinicId != clinicId) {
                    throw AppException.Validation(code = "RECIPIENT_NOT_FOUND", message = "Recipient not found in this clinic")
                }
            }

            val message = messages.sendMessage(
                clinicId = clinicId,
                senderId = caller.id,
                senderName = caller.username,
                recipientId = request.recipientId,
                body = request.body,
            )

            // Push it to whoever's connected right now — REST is still the source of truth
            // (see GET above), this just closes the gap between "sent" and "the next poll".
            val event = realtimeJson.encodeToString(RealtimeEvent.serializer(), RealtimeEvent(type = "message", message = message.toResponse()))
            val recipientId = message.recipientId
            if (recipientId != null) {
                RealtimeHub.sendToUser(clinicId, recipientId, event)
            } else {
                RealtimeHub.broadcastToClinic(clinicId, event, excludeUserId = caller.id)
            }

            call.respond(HttpStatusCode.Created, message.toResponse())
        }

        put("/{id}/read") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val id = call.parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing message id")
            val updated = messages.markRead(id, caller.id)
            if (updated.clinicId != clinicId) {
                throw AppException.NotFound(code = "MESSAGE_NOT_FOUND", message = "Message not found")
            }
            call.respond(updated.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/staff-directory") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(
                clinicUsers.listForClinic(clinicId)
                    .filter { it.isActive && it.id != caller.id }
                    .map { StaffDirectoryEntryResponse(id = it.id, username = it.username, defaultRole = it.defaultRole.name) },
            )
        }
    }
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun Message.toResponse() = MessageResponse(
    id = id,
    clinicId = clinicId,
    senderId = senderId,
    senderName = senderName,
    recipientId = recipientId,
    body = body,
    createdAt = createdAt,
    readAt = readAt,
)
