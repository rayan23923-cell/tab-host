package com.tabhost.shared.model

import kotlinx.serialization.Serializable

enum class DeviceRole { HOST, CLIENT, TV }

@Serializable
data class DeviceInfo(
    val deviceId: String,
    val displayName: String,
    val role: DeviceRole,
)
