package com.tabhost.server.patients.medical

import com.tabhost.server.patients.patient.PatientsTable
import org.jetbrains.exposed.v1.core.Table

object MedicalHistoryTable : Table("patient_medical_history") {
    val id = varchar("id", 36)
    val patientId = reference("patient_id", PatientsTable.id)
    val diagnosis = varchar("diagnosis", 500)
    val diagnosedAt = varchar("diagnosed_at", 32).nullable()
    val notes = text("notes")
    val recordedAt = varchar("recorded_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object AllergiesTable : Table("patient_allergies") {
    val id = varchar("id", 36)
    val patientId = reference("patient_id", PatientsTable.id)
    val allergen = varchar("allergen", 255)
    val severity = varchar("severity", 16)
    val reaction = varchar("reaction", 500)
    val recordedAt = varchar("recorded_at", 64)

    override val primaryKey = PrimaryKey(id)
}
