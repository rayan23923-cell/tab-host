package com.clinicsystem.identity.auth

import com.clinicsystem.identity.user.ClinicUsersTable
import org.jetbrains.exposed.v1.core.Table

object RefreshTokensTable : Table("refresh_tokens") {
    val id = varchar("id", 36)
    val clinicUserId = reference("clinic_user_id", ClinicUsersTable.id)
    val tokenHash = varchar("token_hash", 128).uniqueIndex()
    val issuedAt = varchar("issued_at", 64)
    val expiresAt = varchar("expires_at", 64)
    val revokedAt = varchar("revoked_at", 64).nullable()

    override val primaryKey = PrimaryKey(id)
}
