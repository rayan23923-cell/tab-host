package com.clinicsystem.notes

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class NoteService(private val notes: NoteRepository) {
    suspend fun createNote(clinicId: String, title: String, content: String, id: String? = null): Note {
        if (id != null && notes.findById(id) != null) {
            throw AppException.Conflict(code = "NOTE_ID_TAKEN", message = "A note with this id already exists")
        }
        val note = Note(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            title = title,
            content = content,
            updatedAt = Instant.now().toString(),
        )
        notes.insert(note)
        return note
    }

    suspend fun getNote(id: String): Note = notes.findById(id)
        ?: throw AppException.NotFound(code = "NOTE_NOT_FOUND", message = "Note not found")

    suspend fun listNotes(clinicId: String): List<Note> = notes.listForClinic(clinicId)

    suspend fun updateNote(id: String, title: String, content: String): Note {
        val existing = getNote(id)
        val updated = existing.copy(title = title, content = content, updatedAt = Instant.now().toString())
        notes.update(updated)
        return updated
    }

    suspend fun deleteNote(id: String) {
        getNote(id)
        notes.delete(id)
    }
}

class TodoItemService(private val items: TodoItemRepository) {
    suspend fun createItem(clinicId: String, title: String, id: String? = null): TodoItem {
        if (id != null && items.findById(id) != null) {
            throw AppException.Conflict(code = "TODO_ITEM_ID_TAKEN", message = "A to-do item with this id already exists")
        }
        val item = TodoItem(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            title = title,
            isCompleted = false,
            createdAt = Instant.now().toString(),
        )
        items.insert(item)
        return item
    }

    suspend fun getItem(id: String): TodoItem = items.findById(id)
        ?: throw AppException.NotFound(code = "TODO_ITEM_NOT_FOUND", message = "To-do item not found")

    suspend fun listItems(clinicId: String): List<TodoItem> = items.listForClinic(clinicId)

    suspend fun setCompleted(id: String, isCompleted: Boolean): TodoItem {
        val existing = getItem(id)
        val updated = existing.copy(isCompleted = isCompleted)
        items.update(updated)
        return updated
    }

    suspend fun deleteItem(id: String) {
        getItem(id)
        items.delete(id)
    }
}
