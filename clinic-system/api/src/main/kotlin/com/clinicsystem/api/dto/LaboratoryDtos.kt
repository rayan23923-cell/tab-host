package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** [extra] is a free-form JSON object: normal ranges by sex, panic values, reagent type, notes,
 * formula, description, input options, default value, abnormal-findings map — round-tripped
 * as one opaque blob, same reasoning as `Patient.clinicalData`. */
@Serializable
data class LabTestRequest(
    val name: String,
    val department: String = "",
    val category: String = "",
    val sampleType: String = "",
    val unit: String = "",
    val normalRange: String = "",
    val price: Double = 0.0,
    val inputType: String = "text",
    val extra: JsonElement = JsonObject(emptyMap()),
    val id: String? = null,
)

@Serializable
data class LabTestResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val department: String,
    val category: String,
    val sampleType: String,
    val unit: String,
    val normalRange: String,
    val price: Double,
    val inputType: String,
    val extra: JsonElement,
)

@Serializable
data class LabGroupRequest(
    val name: String,
    val type: String = "group",
    val price: Double = 0.0,
    val description: String = "",
    val testIds: List<String> = emptyList(),
    val id: String? = null,
)

@Serializable
data class LabGroupResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val type: String,
    val price: Double,
    val description: String,
    val testIds: List<String>,
)

@Serializable
data class CreateLabRequestRequest(
    val patientId: String,
    val patientName: String,
    val testIds: List<String> = emptyList(),
    val groupId: String? = null,
    val groupName: String? = null,
    val type: String = "single",
    val date: String,
    val requestedByDoctorId: String? = null,
    val requestedByDoctorName: String? = null,
    val basePrice: Double = 0.0,
    val totalPrice: Double = 0.0,
    val discount: Double = 0.0,
    val id: String? = null,
)

/** Used for both "complete a request" (status/results/notes/sampleType) and lighter updates
 * (payment status, sent-to-accountant) — mirrors how the client's own `LabRequest.copyWith`
 * is used for every mutation after creation. */
@Serializable
data class UpdateLabRequestRequest(
    val status: String,
    val results: JsonElement = JsonObject(emptyMap()),
    val technicianNotes: String? = null,
    val sampleType: String? = null,
    val sentToAccountant: Boolean = false,
    val paymentStatus: String = "unpaid",
    val paidAmount: Double = 0.0,
    val totalPrice: Double? = null,
)

@Serializable
data class LabRequestResponse(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val patientName: String,
    val testIds: List<String>,
    val groupId: String?,
    val groupName: String?,
    val type: String,
    val status: String,
    val date: String,
    val sentToAccountantDate: String?,
    val technicianNotes: String?,
    val sampleType: String?,
    val results: JsonElement,
    val totalPrice: Double,
    val basePrice: Double,
    val discount: Double,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val sentToAccountant: Boolean,
    val paymentStatus: String,
    val paidAmount: Double,
    val createdAt: String,
    val updatedAt: String,
)
