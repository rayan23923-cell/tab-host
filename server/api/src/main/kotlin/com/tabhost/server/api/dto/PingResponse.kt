package com.tabhost.server.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class PingResponse(val success: Boolean = true, val message: String = "pong")
