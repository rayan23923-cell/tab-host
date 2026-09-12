package com.clinicsystem.patients

import org.jetbrains.exposed.v1.core.Table

object PatientFilesTable : Table("patient_files") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36)
    val kind = varchar("kind", 16)
    val originalFileName = varchar("original_file_name", 255)
    val contentType = varchar("content_type", 128)
    val sizeBytes = long("size_bytes")
    val storagePath = varchar("storage_path", 500)
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
