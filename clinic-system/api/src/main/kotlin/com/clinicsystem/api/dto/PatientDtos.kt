package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

@Serializable
data class CreatePatientRequest(
    val name: String,
    val age: String,
    val sex: String,
    /** Optional: lets an offline-first client supply its own id (e.g. one already used
     * locally) instead of getting one assigned by the server. */
    val id: String? = null,
)

/**
 * [clinicalData] is a free-form JSON object: dental chart, tooth surfaces, radiograph tags,
 * anamnesis, treatment plans, ratings, follow-ups, image/drive references — everything the
 * client already treats as one nested blob, never queried field-by-field on the server.
 */
@Serializable
data class UpdatePatientRequest(
    val name: String,
    val age: String,
    val sex: String,
    val phone: String = "",
    val address: String = "",
    val email: String = "",
    val medicalHistory: String = "",
    val allergies: String = "",
    val currentMedications: String = "",
    val chiefComplaint: String = "",
    val diagnosis: String = "",
    val additionalExamNotes: String = "",
    val maritalStatus: String = "Single",
    val isPregnant: Boolean = false,
    val occupation: String = "",
    val referralDoctor: String = "",
    val drugSensitivity: String = "",
    val appointmentDoctor: String = "",
    val appointmentDoctorId: String? = null,
    val appointmentStatus: String = "pending",
    val appointmentNotes: String = "",
    val appointmentRoom: String? = null,
    val isArchived: Boolean = false,
    val nextVisit: String? = null,
    val nextVisitEnd: String? = null,
    val clinicalData: JsonElement = JsonObject(emptyMap()),
)

@Serializable
data class PatientResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val age: String,
    val sex: String,
    val phone: String,
    val address: String,
    val email: String,
    val medicalHistory: String,
    val allergies: String,
    val currentMedications: String,
    val chiefComplaint: String,
    val diagnosis: String,
    val additionalExamNotes: String,
    val maritalStatus: String,
    val isPregnant: Boolean,
    val occupation: String,
    val referralDoctor: String,
    val drugSensitivity: String,
    val appointmentDoctor: String,
    val appointmentDoctorId: String?,
    val appointmentStatus: String,
    val appointmentNotes: String,
    val appointmentRoom: String?,
    val isArchived: Boolean,
    val createdById: String?,
    val sharedWithDoctorIds: List<String>,
    val nextVisit: String?,
    val nextVisitEnd: String?,
    val clinicalData: JsonElement,
    val createdAt: String,
    val updatedAt: String,
)

/** At least one doctor id is required — validated in the route. */
@Serializable
data class ShareCaseRequest(val doctorIds: List<String>)
