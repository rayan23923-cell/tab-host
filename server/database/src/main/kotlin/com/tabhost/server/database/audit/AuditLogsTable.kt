package com.tabhost.server.database.audit

import org.jetbrains.exposed.v1.core.Table

object AuditLogsTable : Table("audit_logs") {
    val id = varchar("id", 36)
    val userId = varchar("user_id", 36)
    val deviceId = varchar("device_id", 36)
    val action = varchar("action", 100)
    val entityType = varchar("entity_type", 100)
    val entityId = varchar("entity_id", 36)
    val occurredAt = varchar("occurred_at", 64)
    val oldValue = text("old_value").nullable()
    val newValue = text("new_value").nullable()
    val ipAddress = varchar("ip_address", 64)

    override val primaryKey = PrimaryKey(id)
}
