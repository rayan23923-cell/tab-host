package com.tabhost.server.identity.device

import com.tabhost.server.identity.user.UsersTable
import org.jetbrains.exposed.v1.core.Table

object DevicesTable : Table("devices") {
    val id = varchar("id", 36)
    val userId = reference("user_id", UsersTable.id)
    val deviceType = varchar("device_type", 32)
    val deviceName = varchar("device_name", 255)
    val appVersion = varchar("app_version", 64)
    val osVersion = varchar("os_version", 64)
    val lastSeenAt = varchar("last_seen_at", 64)
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
