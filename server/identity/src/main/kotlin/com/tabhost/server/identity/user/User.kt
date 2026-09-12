package com.tabhost.server.identity.user

/** Core account fields only. Personal/medical data about staff, if ever needed, is a separate concern. */
data class User(
    val id: String,
    val username: String,
    val passwordHash: String,
    val fullName: String,
    val isActive: Boolean,
    val createdAt: String,
    val updatedAt: String,
)
