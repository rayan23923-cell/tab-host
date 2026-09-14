package com.clinicsystem.identity.auth

interface RefreshTokenRepository {
    suspend fun insert(token: RefreshToken)
    suspend fun findByHash(tokenHash: String): RefreshToken?
    suspend fun revoke(id: String, revokedAt: String)

    /** Deletes rows that can no longer authenticate anything — already revoked, or expired as of [now]. */
    suspend fun deleteExpiredAndRevoked(now: String)
}
