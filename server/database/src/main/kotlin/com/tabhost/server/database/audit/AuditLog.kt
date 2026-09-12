package com.tabhost.server.database.audit

/**
 * One record of a sensitive operation. [action] is a free-form, stable string
 * (e.g. "PATIENT_CREATED") rather than a fixed enum — every module that writes
 * audit entries defines its own action names without touching this type.
 *
 * Never put a password or a token in [oldValue]/[newValue] — everything else,
 * medical data included, is exactly what this log exists to capture.
 */
data class AuditLog(
    val id: String,
    val userId: String,
    val deviceId: String,
    val action: String,
    val entityType: String,
    val entityId: String,
    val occurredAt: String,
    val oldValue: String?,
    val newValue: String?,
    val ipAddress: String,
)
