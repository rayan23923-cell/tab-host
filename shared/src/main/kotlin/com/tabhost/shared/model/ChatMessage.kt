package com.tabhost.shared.model

import kotlinx.serialization.Serializable

@Serializable
data class ChatMessage(
    val id: String,
    val senderDeviceId: String,
    val senderName: String,
    val body: String,
    val sentAt: Long = System.currentTimeMillis(),
)
