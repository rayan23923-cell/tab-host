package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.EditMessageRequest
import com.clinicsystem.api.dto.MessageResponse
import com.clinicsystem.api.dto.SendMessageRequest
import com.clinicsystem.api.dto.StaffDirectoryEntryResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.push.NtfyPush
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
import io.ktor.server.routing.delete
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
            pushMessageEvent(clinicId, "message", message, excludeUserId = caller.id)
            // Everyone on the clinic's ntfy topic sees this, so the text itself is never sent there.
            NtfyPush.send("رسالة جديدة في العيادة", "من ${caller.username}", "speech_balloon")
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

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val id = call.parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing message id")
            val existing = messages.getMessage(id)
            if (existing.clinicId != clinicId) throw AppException.NotFound(code = "MESSAGE_NOT_FOUND", message = "Message not found")
            val request = call.receive<EditMessageRequest>()
            val updated = messages.editMessage(id, caller.id, request.body)
            pushMessageEvent(clinicId, "message_updated", updated, excludeUserId = caller.id)
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_MESSAGES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val id = call.parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing message id")
            val existing = messages.getMessage(id)
            if (existing.clinicId != clinicId) throw AppException.NotFound(code = "MESSAGE_NOT_FOUND", message = "Message not found")
            messages.deleteMessage(id, caller.id)

            val event = realtimeJson.encodeToString(RealtimeEvent.serializer(), RealtimeEvent(type = "message_deleted", messageId = id))
            val recipientId = existing.recipientId
            if (recipientId != null) {
                RealtimeHub.sendToUser(clinicId, recipientId, event)
            } else {
                RealtimeHub.broadcastToClinic(clinicId, event, excludeUserId = caller.id)
            }

            call.respond(HttpStatusCode.NoContent)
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

/** Pushes a "message"/"message_updated" event (both carry the full, current [MessageResponse])
 * to whoever's connected right now — a direct message goes only to its recipient, a broadcast to
 * everyone else in the clinic. REST is still the source of truth (see the `GET` above), this
 * just closes the gap between the change happening and the next poll. */
private suspend fun pushMessageEvent(clinicId: String, type: String, message: Message, excludeUserId: String) {
    val event = realtimeJson.encodeToString(RealtimeEvent.serializer(), RealtimeEvent(type = type, message = message.toResponse()))
    val recipientId = message.recipientId
    if (recipientId != null) {
        RealtimeHub.sendToUser(clinicId, recipientId, event)
    } else {
        RealtimeHub.broadcastToClinic(clinicId, event, excludeUserId = excludeUserId)
    }
}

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
