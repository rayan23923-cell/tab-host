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

    /** Only the original sender may edit their own message. */
    suspend fun editMessage(id: String, editorId: String, newBody: String): Message {
        val existing = getMessage(id)
        if (existing.senderId != editorId) {
            throw AppException.Forbidden(message = "Only the sender can edit this message")
        }
        if (newBody.isBlank()) {
            throw AppException.Validation(code = "EMPTY_MESSAGE", message = "Message body must not be blank")
        }
        messages.updateBody(id, newBody)
        return existing.copy(body = newBody)
    }

    /** Only the original sender may delete their own message. */
    suspend fun deleteMessage(id: String, requesterId: String) {
        val existing = getMessage(id)
        if (existing.senderId != requesterId) {
            throw AppException.Forbidden(message = "Only the sender can delete this message")
        }
        messages.delete(id)
    }
}
