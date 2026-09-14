package com.clinicsystem.database.audit

interface AuditLogRepository {
    suspend fun record(entry: AuditLog)
    suspend fun findForEntity(clinicId: String, entityType: String, entityId: String): List<AuditLog>
    suspend fun findForClinic(clinicId: String): List<AuditLog>
}
