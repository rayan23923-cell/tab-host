package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.AssignQueueWindowRequest
import com.clinicsystem.api.dto.CreateQueueEntryRequest
import com.clinicsystem.api.dto.QueueEntryResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.realtime.broadcastQueueCalled
import com.clinicsystem.api.realtime.broadcastRefresh
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.queue.QueueEntry
import com.clinicsystem.queue.QueueEntryService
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

/** Matches the Flutter client's own `queue` permission group. */
private const val PERMISSION_QUEUE = "queue"

fun Route.queueRoutes(queue: QueueEntryService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/queue") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(queue.listEntries(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateQueueEntryRequest>()

            if (request.patientName.isBlank()) {
                throw AppException.Validation(code = "INVALID_PATIENT_NAME", message = "Patient name must not be blank")
            }

            val entry = queue.createEntry(
                clinicId = clinicId,
                patientName = request.patientName,
                serviceType = request.serviceType,
                timestamp = request.timestamp,
                sequenceNumber = request.sequenceNumber,
                base64Audio = request.base64Audio,
                id = request.id,
                windowId = request.windowId,
            )
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(HttpStatusCode.Created, entry.toResponse())
        }

        put("/{id}/called") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findQueueEntryInClinic(queue, clinicId)
            val updated = queue.markAsCalled(existing.id)
            broadcastRefresh(clinicId, "queue_updated")
            broadcastQueueCalled(
                clinicId = clinicId,
                entryId = updated.id,
                sequenceNumber = updated.sequenceNumber,
                patientName = updated.patientName,
                windowId = updated.windowId,
                sourceUserId = caller.id,
            )
            call.respond(updated.toResponse())
        }

        put("/{id}/window") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findQueueEntryInClinic(queue, clinicId)
            val request = call.receive<AssignQueueWindowRequest>()
            val updated = queue.assignWindow(existing.id, request.windowId)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findQueueEntryInClinic(queue, clinicId)
            queue.deleteEntry(existing.id)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findQueueEntryInClinic(queue: QueueEntryService, clinicId: String): QueueEntry {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing queue entry id")
    val entry = queue.getEntry(id)
    if (entry.clinicId != clinicId) throw AppException.NotFound(code = "QUEUE_ENTRY_NOT_FOUND", message = "Queue entry not found")
    return entry
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun QueueEntry.toResponse() = QueueEntryResponse(
    id = id,
    clinicId = clinicId,
    patientName = patientName,
    serviceType = serviceType,
    timestamp = timestamp,
    sequenceNumber = sequenceNumber,
    isCalled = isCalled,
    windowId = windowId,
    base64Audio = base64Audio,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
