package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** [extra] holds `views`/`tags` (lists) and `inputRequired` (a small config map) as one opaque
 * JSON object — same reasoning as `Patient.clinicalData`. */
@Serializable
data class XRayTypeRequest(
    val name: String,
    val category: String = "",
    val modality: String = "",
    val basePrice: Double = 0.0,
    val reportPrice: Double = 0.0,
    val extra: JsonElement = JsonObject(emptyMap()),
    val id: String? = null,
)

@Serializable
data class XRayTypeResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val modality: String,
    val basePrice: Double,
    val reportPrice: Double,
    val extra: JsonElement,
)

@Serializable
data class CreateXRayRequestRequest(
    val patientId: String,
    val patientName: String,
    val xrayTypeId: String,
    val xrayTypeName: String,
    val category: String = "",
    val modality: String = "",
    val side: String? = null,
    val teeth: List<Int>? = null,
    val arch: String? = null,
    val notes: String = "",
    val date: String,
    val withReport: Boolean = false,
    val totalPrice: Double = 0.0,
    val basePrice: Double = 0.0,
    val discount: Double = 0.0,
    val requestedByDoctorId: String? = null,
    val requestedByDoctorName: String? = null,
    val id: String? = null,
)

/** Mirrors the client's own `XRayRequest.copyWith` — used for every mutation after creation
 * (completing with result files, payment status, manual-send notes). */
@Serializable
data class UpdateXRayRequestRequest(
    val status: String,
    val resultFilePaths: List<String>? = null,
    val technicianNotes: String? = null,
    val notes: String = "",
    val teeth: List<Int>? = null,
    val side: String? = null,
    val arch: String? = null,
    val withReport: Boolean = false,
    val totalPrice: Double? = null,
    val basePrice: Double? = null,
    val discount: Double = 0.0,
    val isManualSend: Boolean = false,
    val sentToAccountant: Boolean = false,
    val paymentStatus: String = "unpaid",
    val paidAmount: Double = 0.0,
    val manualSendNotes: String? = null,
)

@Serializable
data class XRayRequestResponse(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val patientName: String,
    val xrayTypeId: String,
    val xrayTypeName: String,
    val category: String,
    val modality: String,
    val side: String?,
    val teeth: List<Int>?,
    val arch: String?,
    val notes: String,
    val status: String,
    val date: String,
    val sentToAccountantDate: String?,
    val resultFilePaths: List<String>?,
    val technicianNotes: String?,
    val withReport: Boolean,
    val totalPrice: Double,
    val basePrice: Double,
    val discount: Double,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val isManualSend: Boolean,
    val sentToAccountant: Boolean,
    val paymentStatus: String,
    val paidAmount: Double,
    val manualSendNotes: String?,
    val createdAt: String,
    val updatedAt: String,
)
