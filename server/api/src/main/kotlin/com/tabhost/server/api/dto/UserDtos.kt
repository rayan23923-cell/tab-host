package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateUserRequest(
    val username: String,
    val password: String,
    val fullName: String,
    val roleNames: List<String> = emptyList(),
)

@Serializable
data class UserResponse(
    val id: String,
    val username: String,
    val fullName: String,
    val isActive: Boolean,
    val roles: List<String>,
)
