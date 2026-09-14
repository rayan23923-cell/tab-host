package com.clinicsystem.messaging

/**
 * One staff-to-staff message. [recipientId] null means a broadcast to everyone in [clinicId]
 * (e.g. reception announcing something to the whole clinic); set means a direct message between
 * two specific accounts. [senderName] is stored at send time (matching this codebase's existing
 * convention of denormalizing a display name onto the record itself — see `QueueEntry.patientName`)
 * rather than requiring every reader to look the sender up separately.
 *
 * Read tracking ([readAt]) only applies to direct messages: a broadcast has many recipients, and
 * per-recipient read receipts for it would need a separate table this feature doesn't need yet.
 */
data class Message(
    val id: String,
    val clinicId: String,
    val senderId: String,
    val senderName: String,
    val recipientId: String?,
    val body: String,
    val createdAt: String,
    val readAt: String?,
)
