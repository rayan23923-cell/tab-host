package com.clinicsystem.messaging

interface MessageRepository {
    suspend fun insert(message: Message)
    suspend fun findById(id: String): Message?

    /** Every message a given account should see: broadcasts ([Message.recipientId] null) plus
     * direct messages where they're the sender or the recipient — ordered oldest first. */
    suspend fun listVisibleTo(clinicId: String, userId: String): List<Message>

    suspend fun markRead(id: String, readAt: String)

    /** Changes a message's own text in place — used for [MessageService.editMessage]. */
    suspend fun updateBody(id: String, body: String)

    suspend fun delete(id: String)
}
