package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

/**
 * `GET /health` response. Only subsystems that actually exist yet are reported; `websocket`,
 * `storage`, and `backup` are added here as their phases land instead of being faked now.
 */
@Serializable
data class HealthResponse(
    val server: HealthStatus,
    val database: HealthStatus,
)

@Serializable
enum class HealthStatus { UP, DOWN }
