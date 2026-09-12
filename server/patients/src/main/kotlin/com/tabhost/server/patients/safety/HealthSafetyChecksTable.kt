package com.tabhost.server.patients.safety

import com.tabhost.server.patients.patient.PatientsTable
import org.jetbrains.exposed.v1.core.Table

object HealthSafetyChecksTable : Table("health_safety_checks") {
    val id = varchar("id", 36)
    val patientId = reference("patient_id", PatientsTable.id)
    val checkDate = varchar("check_date", 64)
    val result = varchar("result", 16)
    val checkedByUserId = varchar("checked_by_user_id", 36)
    val notes = text("notes")
    val medicalFlags = varchar("medical_flags", 1000)
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
