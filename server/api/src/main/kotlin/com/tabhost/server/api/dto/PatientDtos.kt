package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreatePatientRequest(
    val fullName: String,
    val dateOfBirth: String,
    val gender: String,
    val nationalId: String = "",
)

@Serializable
data class UpdatePatientRequest(
    val fullName: String,
    val dateOfBirth: String,
    val gender: String,
    val nationalId: String = "",
    val isActive: Boolean = true,
)

@Serializable
data class PatientResponse(
    val id: String,
    val fullName: String,
    val dateOfBirth: String,
    val gender: String,
    val nationalId: String,
    val isActive: Boolean,
    val createdAt: String,
    val updatedAt: String,
)

@Serializable
data class PatientContactRequest(
    val phone: String = "",
    val email: String = "",
    val address: String = "",
    val emergencyContactName: String = "",
    val emergencyContactPhone: String = "",
)

@Serializable
data class PatientContactResponse(
    val patientId: String,
    val phone: String,
    val email: String,
    val address: String,
    val emergencyContactName: String,
    val emergencyContactPhone: String,
)

@Serializable
data class AddMedicalHistoryRequest(
    val diagnosis: String,
    val diagnosedAt: String? = null,
    val notes: String = "",
)

@Serializable
data class MedicalHistoryResponse(
    val id: String,
    val patientId: String,
    val diagnosis: String,
    val diagnosedAt: String?,
    val notes: String,
    val recordedAt: String,
)

@Serializable
data class AddAllergyRequest(
    val allergen: String,
    val severity: String,
    val reaction: String = "",
)

@Serializable
data class AllergyResponse(
    val id: String,
    val patientId: String,
    val allergen: String,
    val severity: String,
    val reaction: String,
    val recordedAt: String,
)

@Serializable
data class PatientDocumentResponse(
    val id: String,
    val patientId: String,
    val fileName: String,
    val mimeType: String,
    val sizeBytes: Long,
    val uploadedByUserId: String,
    val uploadedAt: String,
)

@Serializable
data class PerformHealthSafetyCheckRequest(
    val result: String,
    val notes: String = "",
    val medicalFlags: List<String> = emptyList(),
)

@Serializable
data class HealthSafetyCheckResponse(
    val id: String,
    val patientId: String,
    val checkDate: String,
    val result: String,
    val checkedByUserId: String,
    val notes: String,
    val medicalFlags: List<String>,
    val createdAt: String,
)
