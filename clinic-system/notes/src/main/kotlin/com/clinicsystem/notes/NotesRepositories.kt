package com.clinicsystem.notes

interface NoteRepository {
    suspend fun insert(note: Note)
    suspend fun findById(id: String): Note?
    suspend fun listForClinic(clinicId: String): List<Note>
    suspend fun update(note: Note)
    suspend fun delete(id: String)
}

interface TodoItemRepository {
    suspend fun insert(item: TodoItem)
    suspend fun findById(id: String): TodoItem?
    suspend fun listForClinic(clinicId: String): List<TodoItem>
    suspend fun update(item: TodoItem)
    suspend fun delete(id: String)
}
