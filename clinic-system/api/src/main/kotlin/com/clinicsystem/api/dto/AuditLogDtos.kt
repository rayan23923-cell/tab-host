package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class AuditLogResponse(
    val id: String,
    val clinicId: String,
    val userId: String,
    val action: String,
    val entityType: String,
    val entityId: String,
    val occurredAt: String,
    val oldValue: String?,
    val newValue: String?,
    val ipAddress: String,
)
