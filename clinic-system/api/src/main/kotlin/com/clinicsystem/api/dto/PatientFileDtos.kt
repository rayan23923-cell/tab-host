package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class PatientFileResponse(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val kind: String,
    val originalFileName: String,
    val contentType: String,
    val sizeBytes: Long,
    /** Relative path — the caller resolves it against its own configured server base URL,
     * same convention as every other client-facing path in this API. */
    val url: String,
    val createdAt: String,
)
