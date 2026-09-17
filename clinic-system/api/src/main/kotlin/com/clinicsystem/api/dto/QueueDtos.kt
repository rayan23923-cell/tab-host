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
    val windowId: String? = null,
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
    val windowId: String?,
    val base64Audio: String?,
    val createdAt: String,
    val updatedAt: String,
)

@Serializable
data class AssignQueueWindowRequest(val windowId: String?)

@Serializable
data class CreateQueueWindowRequest(
    val name: String,
    val sortOrder: Int = 0,
)

@Serializable
data class UpdateQueueWindowRequest(
    val name: String,
    val sortOrder: Int,
)

@Serializable
data class UpdateQueueWindowStatusRequest(
    val status: String,
    val statusNote: String? = null,
)

@Serializable
data class CallAtWindowRequest(val entryId: String)

@Serializable
data class QueueWindowResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val sortOrder: Int,
    val status: String,
    val statusNote: String?,
    val currentEntryId: String?,
    val createdAt: String,
    val updatedAt: String,
)
