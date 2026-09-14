package com.clinicsystem.messaging

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class MessageService(private val messages: MessageRepository) {
    suspend fun sendMessage(
        clinicId: String,
        senderId: String,
        senderName: String,
        recipientId: String?,
        body: String,
    ): Message {
        if (body.isBlank()) {
            throw AppException.Validation(code = "EMPTY_MESSAGE", message = "Message body must not be blank")
        }
        val message = Message(
            id = Ids.newId(),
            clinicId = clinicId,
            senderId = senderId,
            senderName = senderName,
            recipientId = recipientId,
            body = body,
            createdAt = Instant.now().toString(),
            readAt = null,
        )
        messages.insert(message)
        return message
    }

    suspend fun getMessage(id: String): Message = messages.findById(id)
        ?: throw AppException.NotFound(code = "MESSAGE_NOT_FOUND", message = "Message not found")

    /** Broadcasts plus this account's own direct messages (sent or received), oldest first. */
    suspend fun listVisibleTo(clinicId: String, userId: String): List<Message> =
        messages.listVisibleTo(clinicId, userId)

    /** Only the direct message's own recipient may mark it read — a broadcast has no single
     * "recipient" to do this for (see [Message]'s doc comment). */
    suspend fun markRead(id: String, readerId: String): Message {
        val existing = getMessage(id)
        if (existing.recipientId != readerId) {
            throw AppException.Forbidden(message = "Only the recipient of a direct message can mark it read")
        }
        if (existing.readAt != null) return existing
        val readAt = Instant.now().toString()
        messages.markRead(id, readAt)
        return existing.copy(readAt = readAt)
    }
}
