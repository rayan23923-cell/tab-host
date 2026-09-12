package com.tabhost.server.identity.auth

/** Only [tokenHash] is ever stored — the raw refresh token exists solely in the client's hands. */
data class RefreshToken(
    val id: String,
    val userId: String,
    val deviceId: String,
    val tokenHash: String,
    val issuedAt: String,
    val expiresAt: String,
    val revokedAt: String?,
)
