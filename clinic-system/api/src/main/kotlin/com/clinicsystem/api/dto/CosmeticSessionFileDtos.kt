package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CosmeticSessionFileResponse(
    val id: String,
    val clinicId: String,
    val sessionId: String,
    val kind: String,
    val originalFileName: String,
    val contentType: String,
    val sizeBytes: Long,
    /** Relative path — the caller resolves it against its own configured server base URL,
     * same convention as `PatientFileResponse.url`. */
    val url: String,
    val createdAt: String,
)
