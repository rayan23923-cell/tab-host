package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

/** The single error shape every failed response uses across the whole API. */
@Serializable
data class ErrorResponse(
    val success: Boolean = false,
    val error: ApiError,
)

@Serializable
data class ApiError(
    val code: String,
    val message: String,
)
