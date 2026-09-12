package com.tabhost.server.identity.rbac

data class Role(
    val id: String,
    val name: String,
    val description: String,
)

data class Permission(
    val id: String,
    val code: String,
    val description: String,
)
