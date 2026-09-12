package com.clinicsystem.identity.clinic

import org.jetbrains.exposed.v1.core.Table

object ClinicsTable : Table("clinics") {
    val id = varchar("id", 36)
    val name = varchar("name", 255)
    val isActive = bool("is_active").default(true)
    val address = varchar("address", 500).default("")
    val phone = varchar("phone", 64).default("")
    val settingsJson = text("settings_json").default("{}")
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
