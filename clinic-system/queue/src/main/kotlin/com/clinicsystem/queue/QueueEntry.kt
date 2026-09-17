package com.clinicsystem.queue

/** Matches the Flutter client's `QueueItem` model — one waiting-room ticket. */
data class QueueEntry(
    val id: String,
    val clinicId: String,
    val patientName: String,
    val serviceType: String,
    val timestamp: String,
    val sequenceNumber: Int,
    val isCalled: Boolean,
    /** Which [QueueWindow] this ticket is assigned to, if any — null means the unassigned pool. */
    val windowId: String?,
    /** Base64-encoded TTS announcement audio the client generated for this ticket, round-tripped
     * as-is — the server never decodes or interprets it. */
    val base64Audio: String?,
    val createdAt: String,
    val updatedAt: String,
)
