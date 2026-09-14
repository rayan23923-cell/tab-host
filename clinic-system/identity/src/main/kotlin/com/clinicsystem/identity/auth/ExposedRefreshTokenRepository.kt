package com.clinicsystem.identity.auth

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.isNotNull
import org.jetbrains.exposed.v1.core.less
import org.jetbrains.exposed.v1.core.or
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedRefreshTokenRepository(private val database: Database) : RefreshTokenRepository {

    override suspend fun insert(token: RefreshToken) {
        query {
            RefreshTokensTable.insert {
                it[id] = token.id
                it[clinicUserId] = token.clinicUserId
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

    override suspend fun deleteExpiredAndRevoked(now: String) {
        query {
            RefreshTokensTable.deleteWhere {
                (RefreshTokensTable.expiresAt less now) or (RefreshTokensTable.revokedAt.isNotNull())
            }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toToken(row: ResultRow) = RefreshToken(
        id = row[RefreshTokensTable.id],
        clinicUserId = row[RefreshTokensTable.clinicUserId],
        tokenHash = row[RefreshTokensTable.tokenHash],
        issuedAt = row[RefreshTokensTable.issuedAt],
        expiresAt = row[RefreshTokensTable.expiresAt],
        revokedAt = row[RefreshTokensTable.revokedAt],
    )
}
