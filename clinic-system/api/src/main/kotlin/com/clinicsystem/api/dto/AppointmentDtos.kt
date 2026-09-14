package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateAppointmentRequest(
    val patientId: String? = null,
    val patientName: String,
    val doctorId: String? = null,
    val doctorName: String? = null,
    val scheduledAt: String,
    val durationMinutes: Int = 30,
    val notes: String = "",
    /** Optional: lets an offline-first client supply its own id, as `CreatePatientRequest` does. */
    val id: String? = null,
)

@Serializable
data class UpdateAppointmentRequest(
    val patientId: String? = null,
    val patientName: String,
    val doctorId: String? = null,
    val doctorName: String? = null,
    val scheduledAt: String,
    val durationMinutes: Int = 30,
    val notes: String = "",
)

@Serializable
data class UpdateAppointmentStatusRequest(
    val status: String,
)

@Serializable
data class AppointmentResponse(
    val id: String,
    val clinicId: String,
    val patientId: String?,
    val patientName: String,
    val doctorId: String?,
    val doctorName: String?,
    val scheduledAt: String,
    val durationMinutes: Int,
    val status: String,
    val notes: String,
    val reminderSentAt: String?,
    val createdById: String?,
    val createdAt: String,
    val updatedAt: String,
)
