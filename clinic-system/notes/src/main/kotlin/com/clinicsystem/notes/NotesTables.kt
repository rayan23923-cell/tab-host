package com.clinicsystem.notes

import org.jetbrains.exposed.v1.core.Table

object NotesTable : Table("notes") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val title = varchar("title", 255)
    val content = text("content").default("")
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object TodoItemsTable : Table("todo_items") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val title = varchar("title", 500)
    val isCompleted = bool("is_completed").default(false)
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
