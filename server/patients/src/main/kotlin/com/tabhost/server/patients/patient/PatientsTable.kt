package com.tabhost.server.patients.patient

import org.jetbrains.exposed.v1.core.Table

object PatientsTable : Table("patients") {
    val id = varchar("id", 36)
    val fullName = varchar("full_name", 255)
    val dateOfBirth = varchar("date_of_birth", 32)
    val gender = varchar("gender", 16)
    val nationalId = varchar("national_id", 64)
    val isActive = bool("is_active")
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
