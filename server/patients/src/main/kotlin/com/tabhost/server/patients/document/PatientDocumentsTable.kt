package com.tabhost.server.patients.document

import com.tabhost.server.patients.patient.PatientsTable
import org.jetbrains.exposed.v1.core.Table

object PatientDocumentsTable : Table("patient_documents") {
    val id = varchar("id", 36)
    val patientId = reference("patient_id", PatientsTable.id)
    val fileName = varchar("file_name", 255)
    val mimeType = varchar("mime_type", 127)
    val sizeBytes = long("size_bytes")
    val storagePath = varchar("storage_path", 1000)
    val uploadedByUserId = varchar("uploaded_by_user_id", 36)
    val uploadedAt = varchar("uploaded_at", 64)

    override val primaryKey = PrimaryKey(id)
}
