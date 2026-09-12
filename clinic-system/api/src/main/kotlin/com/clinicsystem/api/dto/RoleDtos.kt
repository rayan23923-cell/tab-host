package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

/** One entry per [com.clinicsystem.identity.user.UserRole] value — the fixed role catalog. */
@Serializable
data class RoleResponse(
    val name: String,
)

@Serializable
data class RoleTemplateRequest(
    val permissions: List<String>,
)

@Serializable
data class RoleTemplateResponse(
    val clinicId: String,
    val role: String,
    val permissions: List<String>,
)
