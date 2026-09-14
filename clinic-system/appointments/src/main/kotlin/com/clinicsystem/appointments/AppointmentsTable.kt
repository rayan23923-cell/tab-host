package com.clinicsystem.appointments

import org.jetbrains.exposed.v1.core.Table

object AppointmentsTable : Table("appointments") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36).nullable()
    val patientName = varchar("patient_name", 255)
    val doctorId = varchar("doctor_id", 36).nullable()
    val doctorName = varchar("doctor_name", 255).nullable()
    val scheduledAt = varchar("scheduled_at", 64)
    val durationMinutes = integer("duration_minutes").default(30)
    val status = varchar("status", 32).default("scheduled")
    val notes = text("notes").default("")
    val reminderSentAt = varchar("reminder_sent_at", 64).nullable()
    val createdById = varchar("created_by_id", 36).nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
