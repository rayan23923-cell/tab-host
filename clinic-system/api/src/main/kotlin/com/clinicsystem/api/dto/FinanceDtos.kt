package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CostEntryRequest(
    val patientId: String,
    val serviceName: String,
    val totalAmount: Double,
    val paidAmount: Double,
    val date: String,
    val department: String? = null,
    val doctorId: String? = null,
    val technicianId: String? = null,
    val isDevice: Boolean = false,
    val isMaterial: Boolean = false,
    /** Optional: lets an offline-first client supply its own id, as `CreatePatientRequest` does. */
    val id: String? = null,
)

@Serializable
data class CostEntryResponse(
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

/** [attachmentPaths] is a list of the client's own local file paths — the server round-trips
 * it as-is and never interprets it, same reasoning as `Patient.clinicalData`. */
@Serializable
data class ExpenseEntryRequest(
    val description: String,
    val amount: Double,
    val date: String,
    val category: String,
    val paymentMethod: String = "cash",
    val notes: String = "",
    val attachmentPaths: List<String> = emptyList(),
    val department: String? = null,
    val staffId: String? = null,
    val id: String? = null,
)

@Serializable
data class ExpenseEntryResponse(
    val id: String,
    val clinicId: String,
    val description: String,
    val amount: Double,
    val date: String,
    val category: String,
    val paymentMethod: String,
    val notes: String,
    val attachmentPaths: List<String>,
    val department: String?,
    val staffId: String?,
    val createdAt: String,
    val updatedAt: String,
)
