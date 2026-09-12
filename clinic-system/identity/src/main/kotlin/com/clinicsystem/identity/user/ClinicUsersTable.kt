package com.clinicsystem.identity.user

import com.clinicsystem.identity.clinic.ClinicsTable
import org.jetbrains.exposed.v1.core.Table

object ClinicUsersTable : Table("clinic_users") {
    val id = varchar("id", 36)
    val clinicId = reference("clinic_id", ClinicsTable.id)
    val username = varchar("username", 255)
    val email = varchar("email", 255).uniqueIndex()
    val passwordHash = varchar("password_hash", 255)
    val defaultRole = varchar("default_role", 32)
    // Comma-joined feature codes (e.g. "patients,queue,notes") — simple, and none of the
    // client's feature codes contain a comma, same convention used for medicalFlags elsewhere.
    val permissionsCsv = text("permissions_csv").default("")
    val isSuperAdmin = bool("is_super_admin").default(false)
    val isActive = bool("is_active").default(true)
    val language = varchar("language", 8).default("en")
    val profileImage = varchar("profile_image", 500).nullable()
    val profileImageContentType = text("profile_image_content_type").nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
