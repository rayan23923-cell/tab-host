package com.clinicsystem.notes

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedNoteRepository(private val database: Database) : NoteRepository {
    override suspend fun insert(note: Note) {
        query(database) {
            NotesTable.insert {
                it[id] = note.id
                it[clinicId] = note.clinicId
                it[title] = note.title
                it[content] = note.content
                it[updatedAt] = note.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): Note? = query(database) {
        NotesTable.selectAll().where { NotesTable.id eq id }.map(::toNote).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<Note> = query(database) {
        NotesTable.selectAll()
            .where { NotesTable.clinicId eq clinicId }
            .orderBy(NotesTable.updatedAt, SortOrder.DESC)
            .map(::toNote)
    }

    override suspend fun update(note: Note) {
        query(database) {
            NotesTable.update({ NotesTable.id eq note.id }) {
                it[title] = note.title
                it[content] = note.content
                it[updatedAt] = note.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { NotesTable.deleteWhere { NotesTable.id eq id } }
    }

    private fun toNote(row: ResultRow) = Note(
        id = row[NotesTable.id],
        clinicId = row[NotesTable.clinicId],
        title = row[NotesTable.title],
        content = row[NotesTable.content],
        updatedAt = row[NotesTable.updatedAt],
    )
}

class ExposedTodoItemRepository(private val database: Database) : TodoItemRepository {
    override suspend fun insert(item: TodoItem) {
        query(database) {
            TodoItemsTable.insert {
                it[id] = item.id
                it[clinicId] = item.clinicId
                it[title] = item.title
                it[isCompleted] = item.isCompleted
                it[createdAt] = item.createdAt
            }
        }
    }

    override suspend fun findById(id: String): TodoItem? = query(database) {
        TodoItemsTable.selectAll().where { TodoItemsTable.id eq id }.map(::toItem).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<TodoItem> = query(database) {
        TodoItemsTable.selectAll()
            .where { TodoItemsTable.clinicId eq clinicId }
            .orderBy(TodoItemsTable.createdAt, SortOrder.DESC)
            .map(::toItem)
    }

    override suspend fun update(item: TodoItem) {
        query(database) {
            TodoItemsTable.update({ TodoItemsTable.id eq item.id }) {
                it[title] = item.title
                it[isCompleted] = item.isCompleted
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { TodoItemsTable.deleteWhere { TodoItemsTable.id eq id } }
    }

    private fun toItem(row: ResultRow) = TodoItem(
        id = row[TodoItemsTable.id],
        clinicId = row[TodoItemsTable.clinicId],
        title = row[TodoItemsTable.title],
        isCompleted = row[TodoItemsTable.isCompleted],
        createdAt = row[TodoItemsTable.createdAt],
    )
}
