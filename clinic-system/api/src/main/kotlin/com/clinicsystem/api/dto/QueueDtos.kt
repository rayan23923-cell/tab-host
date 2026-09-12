package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateQueueEntryRequest(
    val patientName: String,
    val serviceType: String = "",
    val timestamp: String,
    val sequenceNumber: Int,
    val base64Audio: String? = null,
    /** Optional: lets an offline-first client supply its own id, as `CreatePatientRequest` does. */
    val id: String? = null,
)

@Serializable
data class QueueEntryResponse(
    val id: String,
    val clinicId: String,
    val patientName: String,
    val serviceType: String,
    val timestamp: String,
    val sequenceNumber: Int,
    val isCalled: Boolean,
    val base64Audio: String?,
    val createdAt: String,
    val updatedAt: String,
)
