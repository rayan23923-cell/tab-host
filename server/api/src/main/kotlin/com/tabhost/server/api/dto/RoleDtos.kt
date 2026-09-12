package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class CreateRoleRequest(val name: String, val description: String = "")

@Serializable
data class GrantPermissionRequest(val permissionCode: String)

@Serializable
data class RoleResponse(
    val id: String,
    val name: String,
    val description: String,
    val permissions: List<String>,
)

@Serializable
data class PermissionResponse(
    val id: String,
    val code: String,
    val description: String,
)
