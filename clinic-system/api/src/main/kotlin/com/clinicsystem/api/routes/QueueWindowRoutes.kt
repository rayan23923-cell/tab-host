package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.CallAtWindowRequest
import com.clinicsystem.api.dto.CreateQueueWindowRequest
import com.clinicsystem.api.dto.QueueWindowResponse
import com.clinicsystem.api.dto.UpdateQueueWindowRequest
import com.clinicsystem.api.dto.UpdateQueueWindowStatusRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.realtime.broadcastRefresh
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.queue.QueueWindow
import com.clinicsystem.queue.QueueWindowService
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

/** Matches the Flutter client's own `queue` permission group — same gate as `queueRoutes`, since a
 * window is just a lane within the same clinic's queue. */
private const val PERMISSION_QUEUE = "queue"

fun Route.queueWindowRoutes(windows: QueueWindowService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/queue-windows") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(windows.listWindows(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateQueueWindowRequest>()
            val window = windows.createWindow(clinicId, request.name, request.sortOrder)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(HttpStatusCode.Created, window.toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findWindowInClinic(windows, clinicId)
            val request = call.receive<UpdateQueueWindowRequest>()
            val updated = windows.updateWindow(existing.id, request.name, request.sortOrder)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(updated.toResponse())
        }

        put("/{id}/status") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findWindowInClinic(windows, clinicId)
            val request = call.receive<UpdateQueueWindowStatusRequest>()
            val updated = windows.updateStatus(existing.id, request.status, request.statusNote)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(updated.toResponse())
        }

        put("/{id}/call") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findWindowInClinic(windows, clinicId)
            val request = call.receive<CallAtWindowRequest>()
            val updated = windows.callEntry(existing.id, request.entryId)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_QUEUE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findWindowInClinic(windows, clinicId)
            windows.deleteWindow(existing.id)
            broadcastRefresh(clinicId, "queue_updated")
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findWindowInClinic(windows: QueueWindowService, clinicId: String): QueueWindow {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing queue window id")
    val window = windows.getWindow(id)
    if (window.clinicId != clinicId) throw AppException.NotFound(code = "QUEUE_WINDOW_NOT_FOUND", message = "Queue window not found")
    return window
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun QueueWindow.toResponse() = QueueWindowResponse(
    id = id,
    clinicId = clinicId,
    name = name,
    sortOrder = sortOrder,
    status = status,
    statusNote = statusNote,
    currentEntryId = currentEntryId,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
