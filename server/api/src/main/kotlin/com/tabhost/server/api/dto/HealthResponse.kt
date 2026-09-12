package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

/**
 * `GET /health` response. Only subsystems that actually exist yet are reported; `websocket`
 * and `backup` are added here as their phases land instead of being faked now.
 */
@Serializable
data class HealthResponse(
    val server: HealthStatus,
    val database: HealthStatus,
    val storage: StorageInfo,
)

@Serializable
enum class HealthStatus { UP, DOWN }

@Serializable
enum class StorageLevel { OK, WARNING, CRITICAL_WARNING, CRITICAL }

@Serializable
data class StorageInfo(
    val level: StorageLevel,
    val usedPercent: Int,
    val freeBytes: Long,
    val totalBytes: Long,
)
