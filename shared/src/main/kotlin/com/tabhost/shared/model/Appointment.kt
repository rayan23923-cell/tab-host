package com.tabhost.shared.model

import kotlinx.serialization.Serializable

enum class AppointmentStatus { SCHEDULED, IN_PROGRESS, COMPLETED, CANCELLED }

@Serializable
data class Appointment(
    val id: String,
    val patientId: String,
    val title: String,
    val startTimeMillis: Long,
    val durationMinutes: Int = 30,
    val status: AppointmentStatus = AppointmentStatus.SCHEDULED,
    val notes: String = "",
    val updatedAt: Long = System.currentTimeMillis(),
)
