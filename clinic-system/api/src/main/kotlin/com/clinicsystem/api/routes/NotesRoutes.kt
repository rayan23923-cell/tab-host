package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.CreateTodoItemRequest
import com.clinicsystem.api.dto.NoteRequest
import com.clinicsystem.api.dto.NoteResponse
import com.clinicsystem.api.dto.TodoItemResponse
import com.clinicsystem.api.dto.UpdateTodoItemRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.notes.Note
import com.clinicsystem.notes.NoteService
import com.clinicsystem.notes.TodoItem
import com.clinicsystem.notes.TodoItemService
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

/** Matches the Flutter client's own `notes` permission group. */
private const val PERMISSION_NOTES = "notes"

/** Matches the Flutter client's own `dashboard_todo` permission group ("Dashboard To-Do List") —
 * the client's separate `inventory_todo` group has no backing model/collection yet. */
private const val PERMISSION_TODO = "dashboard_todo"

fun Route.notesRoutes(notes: NoteService, todos: TodoItemService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/notes") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_NOTES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(notes.listNotes(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_NOTES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<NoteRequest>()
            val note = notes.createNote(clinicId = clinicId, title = request.title, content = request.content, id = request.id)
            call.respond(HttpStatusCode.Created, note.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_NOTES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findNoteInClinic(notes, clinicId)
            val request = call.receive<NoteRequest>()
            val updated = notes.updateNote(existing.id, request.title, request.content)
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_NOTES)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findNoteInClinic(notes, clinicId)
            notes.deleteNote(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/todos") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_TODO)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(todos.listItems(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_TODO)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateTodoItemRequest>()
            val item = todos.createItem(clinicId = clinicId, title = request.title, id = request.id)
            call.respond(HttpStatusCode.Created, item.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_TODO)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTodoItemInClinic(todos, clinicId)
            val request = call.receive<UpdateTodoItemRequest>()
            val updated = todos.setCompleted(existing.id, request.isCompleted)
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_TODO)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTodoItemInClinic(todos, clinicId)
            todos.deleteItem(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findNoteInClinic(notes: NoteService, clinicId: String): Note {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing note id")
    val note = notes.getNote(id)
    if (note.clinicId != clinicId) throw AppException.NotFound(code = "NOTE_NOT_FOUND", message = "Note not found")
    return note
}

private suspend fun ApplicationCall.findTodoItemInClinic(todos: TodoItemService, clinicId: String): TodoItem {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing to-do item id")
    val item = todos.getItem(id)
    if (item.clinicId != clinicId) throw AppException.NotFound(code = "TODO_ITEM_NOT_FOUND", message = "To-do item not found")
    return item
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun Note.toResponse() = NoteResponse(id = id, clinicId = clinicId, title = title, content = content, updatedAt = updatedAt)

private fun TodoItem.toResponse() = TodoItemResponse(id = id, clinicId = clinicId, title = title, isCompleted = isCompleted, createdAt = createdAt)
