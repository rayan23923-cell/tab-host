package com.tabhost.server.database.audit

interface AuditLogRepository {
    suspend fun record(entry: AuditLog)
    suspend fun findForEntity(entityType: String, entityId: String): List<AuditLog>
    suspend fun findForUser(userId: String): List<AuditLog>
}
