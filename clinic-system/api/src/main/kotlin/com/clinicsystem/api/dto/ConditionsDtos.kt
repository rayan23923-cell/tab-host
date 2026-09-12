package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class MedicalConditionRequest(
    val name: String,
    val category: String = "General",
    val imagePath: String? = null,
    val isLocked: Boolean = false,
    val id: String? = null,
)

@Serializable
data class MedicalConditionResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val imagePath: String?,
    val isLocked: Boolean,
)

@Serializable
data class OralConditionRequest(
    val name: String,
    val category: String = "General",
    val imagePath: String? = null,
    val isLocked: Boolean = false,
    val id: String? = null,
)

@Serializable
data class OralConditionResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val imagePath: String?,
    val isLocked: Boolean,
)
