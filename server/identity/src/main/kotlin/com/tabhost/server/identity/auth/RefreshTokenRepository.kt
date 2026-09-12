package com.tabhost.server.identity.auth

interface RefreshTokenRepository {
    suspend fun insert(token: RefreshToken)
    suspend fun findByHash(tokenHash: String): RefreshToken?
    suspend fun revoke(id: String, revokedAt: String)
    suspend fun revokeAllForDevice(deviceId: String, revokedAt: String)
}
