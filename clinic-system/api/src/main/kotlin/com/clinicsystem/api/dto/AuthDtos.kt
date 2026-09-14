package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class LoginRequest(val email: String, val password: String)

@Serializable
data class RefreshRequest(val refreshToken: String)

@Serializable
data class LogoutRequest(val refreshToken: String)

@Serializable
data class ChangePasswordRequest(val currentPassword: String, val newPassword: String)

@Serializable
data class TokenResponse(
    val accessToken: String,
    val accessTokenExpiresAt: String,
    val refreshToken: String,
    val refreshTokenExpiresAt: String,
    val user: AuthenticatedUserResponse,
)

@Serializable
data class AuthenticatedUserResponse(
    val id: String,
    val clinicId: String,
    val username: String,
    val email: String,
    val defaultRole: String,
    val permissions: List<String>,
    val isSuperAdmin: Boolean,
    val profileImage: String?,
)
