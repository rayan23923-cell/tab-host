package com.tabhost.server.patients.document

/** Bytes live on disk (see [DocumentStorage]); only this metadata is in the database. */
data class PatientDocument(
    val id: String,
    val patientId: String,
    val fileName: String,
    val mimeType: String,
    val sizeBytes: Long,
    val storagePath: String,
    val uploadedByUserId: String,
    val uploadedAt: String,
)
