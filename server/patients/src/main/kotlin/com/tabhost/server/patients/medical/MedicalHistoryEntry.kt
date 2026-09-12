package com.tabhost.server.patients.medical

data class MedicalHistoryEntry(
    val id: String,
    val patientId: String,
    val diagnosis: String,
    val diagnosedAt: String?,
    val notes: String,
    val recordedAt: String,
)

enum class AllergySeverity { MILD, MODERATE, SEVERE }

data class AllergyEntry(
    val id: String,
    val patientId: String,
    val allergen: String,
    val severity: AllergySeverity,
    val reaction: String,
    val recordedAt: String,
)
