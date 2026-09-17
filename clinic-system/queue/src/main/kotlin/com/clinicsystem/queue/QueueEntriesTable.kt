package com.clinicsystem.queue

import org.jetbrains.exposed.v1.core.Table

object QueueEntriesTable : Table("queue_entries") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientName = varchar("patient_name", 255)
    val serviceType = varchar("service_type", 64).default("")
    val timestamp = varchar("timestamp", 64)
    val sequenceNumber = integer("sequence_number")
    val isCalled = bool("is_called").default(false)
    val windowId = varchar("window_id", 36).nullable()
    val base64Audio = text("base64_audio").nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
