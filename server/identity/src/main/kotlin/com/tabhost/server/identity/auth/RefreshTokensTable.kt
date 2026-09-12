package com.tabhost.server.identity.auth

import com.tabhost.server.identity.device.DevicesTable
import com.tabhost.server.identity.user.UsersTable
import org.jetbrains.exposed.v1.core.Table

object RefreshTokensTable : Table("refresh_tokens") {
    val id = varchar("id", 36)
    val userId = reference("user_id", UsersTable.id)
    val deviceId = reference("device_id", DevicesTable.id)
    val tokenHash = varchar("token_hash", 128).uniqueIndex()
    val issuedAt = varchar("issued_at", 64)
    val expiresAt = varchar("expires_at", 64)
    val revokedAt = varchar("revoked_at", 64).nullable()

    override val primaryKey = PrimaryKey(id)
}
