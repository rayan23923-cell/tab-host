package com.clinicsystem.database.audit

/**
 * One record of a sensitive operation. [action] is a free-form, stable string (e.g.
 * "PATIENT_CREATED") rather than a fixed enum — every module that writes audit entries defines
 * its own action names without touching this type. Ported from `server/`'s own audit log
 * (`com.tabhost.server.database.audit`), which predates this project and has already proven the
 * shape out.
 *
 * Never put a password or a token in [oldValue]/[newValue] — everything else, medical data
 * included, is exactly what this log exists to capture.
 */
data class AuditLog(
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
