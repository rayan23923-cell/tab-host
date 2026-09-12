package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateClinicRequest(
    val name: String,
    val address: String = "",
    val phone: String = "",
    val adminUsername: String,
    val adminEmail: String,
    val adminPassword: String,
)

@Serializable
data class UpdateClinicRequest(
    val name: String,
    val address: String = "",
    val phone: String = "",
    val isActive: Boolean = true,
)

@Serializable
data class ClinicResponse(
    val id: String,
    val name: String,
    val isActive: Boolean,
    val address: String,
    val phone: String,
    val createdAt: String,
)
