package com.clinicsystem.identity.auth

/** Only [tokenHash] is ever stored — the raw refresh token exists solely in the client's hands. */
data class RefreshToken(
    val id: String,
    val clinicUserId: String,
    val tokenHash: String,
    val issuedAt: String,
    val expiresAt: String,
    val revokedAt: String?,
)
