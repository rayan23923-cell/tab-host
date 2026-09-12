package com.clinicsystem.prescriptions

import org.jetbrains.exposed.v1.core.Table

object PrescriptionsTable : Table("prescriptions") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36).nullable()
    val patientName = varchar("patient_name", 255)
    val age = varchar("age", 32).default("")
    val sex = varchar("sex", 32).default("")
    val notes = text("notes").default("")
    val prefix = varchar("prefix", 64).default("")
    val suffix = varchar("suffix", 64).default("")
    val requestedByDoctorId = varchar("requested_by_doctor_id", 36).nullable()
    val requestedByDoctorName = varchar("requested_by_doctor_name", 255).nullable()
    val status = varchar("status", 32).default("pending")
    val date = varchar("date", 64)
    val drugsJson = text("drugs_json").default("[]")
    val createdById = varchar("created_by_id", 36).nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
