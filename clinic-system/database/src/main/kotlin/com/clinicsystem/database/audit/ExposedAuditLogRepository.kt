package com.clinicsystem.database.audit

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedAuditLogRepository(private val database: Database) : AuditLogRepository {

    override suspend fun record(entry: AuditLog) {
        query {
            AuditLogsTable.insert {
                it[id] = entry.id
                it[clinicId] = entry.clinicId
                it[userId] = entry.userId
                it[action] = entry.action
                it[entityType] = entry.entityType
                it[entityId] = entry.entityId
                it[occurredAt] = entry.occurredAt
                it[oldValue] = entry.oldValue
                it[newValue] = entry.newValue
                it[ipAddress] = entry.ipAddress
            }
        }
    }

    override suspend fun findForEntity(clinicId: String, entityType: String, entityId: String): List<AuditLog> = query {
        AuditLogsTable.selectAll()
            .where {
                (AuditLogsTable.clinicId eq clinicId) and
                    (AuditLogsTable.entityType eq entityType) and
                    (AuditLogsTable.entityId eq entityId)
            }
            .orderBy(AuditLogsTable.occurredAt, SortOrder.DESC)
            .map(::toAuditLog)
    }

    override suspend fun findForClinic(clinicId: String): List<AuditLog> = query {
        AuditLogsTable.selectAll()
            .where { AuditLogsTable.clinicId eq clinicId }
            .orderBy(AuditLogsTable.occurredAt, SortOrder.DESC)
            .map(::toAuditLog)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toAuditLog(row: ResultRow) = AuditLog(
        id = row[AuditLogsTable.id],
        clinicId = row[AuditLogsTable.clinicId],
        userId = row[AuditLogsTable.userId],
        action = row[AuditLogsTable.action],
        entityType = row[AuditLogsTable.entityType],
        entityId = row[AuditLogsTable.entityId],
        occurredAt = row[AuditLogsTable.occurredAt],
        oldValue = row[AuditLogsTable.oldValue],
        newValue = row[AuditLogsTable.newValue],
        ipAddress = row[AuditLogsTable.ipAddress],
    )
}
