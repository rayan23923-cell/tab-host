package com.tabhost.shared.model

import kotlinx.serialization.Serializable

@Serializable
data class Patient(
    val id: String,
    val fullName: String,
    val phone: String = "",
    val dateOfBirth: String = "",
    val notes: String = "",
    val updatedAt: Long = System.currentTimeMillis(),
)
