package com.clinicsystem.conditions

import org.jetbrains.exposed.v1.core.Table

object MedicalConditionsTable : Table("medical_conditions") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val category = varchar("category", 128).default("General")
    val imagePath = varchar("image_path", 500).nullable()
    val isLocked = bool("is_locked").default(false)

    override val primaryKey = PrimaryKey(id)
}

object OralConditionsTable : Table("oral_conditions") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val category = varchar("category", 128).default("General")
    val imagePath = varchar("image_path", 500).nullable()
    val isLocked = bool("is_locked").default(false)

    override val primaryKey = PrimaryKey(id)
}
