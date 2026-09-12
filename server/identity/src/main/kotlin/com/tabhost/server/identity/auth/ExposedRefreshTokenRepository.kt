package com.tabhost.server.identity.auth

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedRefreshTokenRepository(private val database: Database) : RefreshTokenRepository {

    override suspend fun insert(token: RefreshToken) {
        query {
            RefreshTokensTable.insert {
                it[id] = token.id
                it[userId] = token.userId
                it[deviceId] = token.deviceId
                it[tokenHash] = token.tokenHash
                it[issuedAt] = token.issuedAt
                it[expiresAt] = token.expiresAt
                it[revokedAt] = token.revokedAt
            }
        }
    }

    override suspend fun findByHash(tokenHash: String): RefreshToken? = query {
        RefreshTokensTable.selectAll().where { RefreshTokensTable.tokenHash eq tokenHash }.map(::toToken).singleOrNull()
    }

    override suspend fun revoke(id: String, revokedAt: String) {
        query {
            RefreshTokensTable.update({ RefreshTokensTable.id eq id }) {
                it[RefreshTokensTable.revokedAt] = revokedAt
            }
        }
    }

    override suspend fun revokeAllForDevice(deviceId: String, revokedAt: String) {
        query {
            RefreshTokensTable.update({ RefreshTokensTable.deviceId eq deviceId }) {
                it[RefreshTokensTable.revokedAt] = revokedAt
            }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toToken(row: ResultRow) = RefreshToken(
        id = row[RefreshTokensTable.id],
        userId = row[RefreshTokensTable.userId],
        deviceId = row[RefreshTokensTable.deviceId],
        tokenHash = row[RefreshTokensTable.tokenHash],
        issuedAt = row[RefreshTokensTable.issuedAt],
        expiresAt = row[RefreshTokensTable.expiresAt],
        revokedAt = row[RefreshTokensTable.revokedAt],
    )
}
