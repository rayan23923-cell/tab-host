package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class SendMessageRequest(
    val recipientId: String? = null,
    val body: String,
)

@Serializable
data class EditMessageRequest(
    val body: String,
)

@Serializable
data class MessageResponse(
    val id: String,
    val clinicId: String,
    val senderId: String,
    val senderName: String,
    val recipientId: String?,
    val body: String,
    val createdAt: String,
    val readAt: String?,
)

/** Minimal per-account info needed to pick a message recipient — no email, no permissions, so
 * this is safe to expose to any account with the `messages` permission, not just `system_users`
 * (account management is a separate, more sensitive concern from knowing colleagues' names). */
@Serializable
data class StaffDirectoryEntryResponse(
    val id: String,
    val username: String,
    val defaultRole: String,
)
