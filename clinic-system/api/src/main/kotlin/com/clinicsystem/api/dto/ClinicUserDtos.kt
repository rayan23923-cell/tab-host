package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateClinicUserRequest(
    val username: String,
    val email: String,
    val password: String,
    val defaultRole: String,
    val permissions: List<String> = emptyList(),
)

@Serializable
data class UpdateClinicUserRequest(
    val username: String,
    val email: String,
    val defaultRole: String,
    val permissions: List<String>,
    val isActive: Boolean,
    val language: String = "en",
)

@Serializable
data class ClinicUserResponse(
    val id: String,
    val clinicId: String,
    val username: String,
    val email: String,
    val defaultRole: String,
    val permissions: List<String>,
    val isSuperAdmin: Boolean,
    val isActive: Boolean,
    val language: String,
    val profileImage: String?,
    val createdAt: String,
    val updatedAt: String,
)
