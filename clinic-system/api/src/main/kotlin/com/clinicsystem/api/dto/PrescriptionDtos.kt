package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement

/**
 * [drugs] is a free-form JSON array: the client's own `Drug` objects, round-tripped as one
 * opaque blob — the server never queries into it. Matches `Patient.clinicalData`'s reasoning.
 */
@Serializable
data class CreatePrescriptionRequest(
    val patientId: String? = null,
    val patientName: String,
    val age: String = "",
    val sex: String = "",
    val notes: String = "",
    val prefix: String = "",
    val suffix: String = "",
    val requestedByDoctorId: String? = null,
    val requestedByDoctorName: String? = null,
    val date: String,
    val drugs: JsonElement = JsonArray(emptyList()),
    /** Optional: lets an offline-first client supply its own id, as `CreatePatientRequest` does. */
    val id: String? = null,
)

@Serializable
data class UpdatePrescriptionStatusRequest(
    val status: String,
)

@Serializable
data class PrescriptionResponse(
    val id: String,
    val clinicId: String,
    val patientId: String?,
    val patientName: String,
    val age: String,
    val sex: String,
    val notes: String,
    val prefix: String,
    val suffix: String,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val status: String,
    val date: String,
    val drugs: JsonElement,
    val createdById: String?,
    val createdAt: String,
    val updatedAt: String,
)
