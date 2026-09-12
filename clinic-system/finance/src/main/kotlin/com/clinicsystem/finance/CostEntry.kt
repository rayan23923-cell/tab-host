package com.clinicsystem.finance

/** Matches the Flutter client's `Cost` model — one payment record against a patient/service. */
data class CostEntry(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val serviceName: String,
    val totalAmount: Double,
    val paidAmount: Double,
    val date: String,
    val department: String?,
    val doctorId: String?,
    val technicianId: String?,
    val isDevice: Boolean,
    val isMaterial: Boolean,
    val createdAt: String,
    val updatedAt: String,
)
