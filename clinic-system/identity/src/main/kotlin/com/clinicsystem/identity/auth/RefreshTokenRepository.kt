package com.clinicsystem.identity.auth

interface RefreshTokenRepository {
    suspend fun insert(token: RefreshToken)
    suspend fun findByHash(tokenHash: String): RefreshToken?
    suspend fun revoke(id: String, revokedAt: String)
}
