package com.clinicsystem.queue

import org.jetbrains.exposed.v1.core.Table

object QueueWindowsTable : Table("queue_windows") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val sortOrder = integer("sort_order").default(0)
    val status = varchar("status", 16).default("waiting")
    val statusNote = varchar("status_note", 255).nullable()
    val currentEntryId = varchar("current_entry_id", 36).nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
