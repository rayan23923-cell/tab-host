package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class LoginRequest(
    val username: String,
    val password: String,
    val deviceType: String,
    val deviceName: String = "",
    val appVersion: String = "",
    val osVersion: String = "",
)

@Serializable
data class RefreshRequest(val refreshToken: String)

@Serializable
data class LogoutRequest(val refreshToken: String)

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
    val username: String,
    val fullName: String,
    val roles: List<String>,
)
