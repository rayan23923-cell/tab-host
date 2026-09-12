package com.tabhost.server.patients.patient

enum class Gender { MALE, FEMALE, OTHER }

/** Core demographic record only — contact details and clinical data live in their own tables. */
data class Patient(
    val id: String,
    val fullName: String,
    val dateOfBirth: String,
    val gender: Gender,
    val nationalId: String,
    val isActive: Boolean,
    val createdAt: String,
    val updatedAt: String,
)
