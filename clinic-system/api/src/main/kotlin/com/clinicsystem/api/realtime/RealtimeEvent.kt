package com.clinicsystem.api.realtime

import com.clinicsystem.api.dto.MessageResponse
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Envelope for everything pushed over the real-time WebSocket — `type` lets the client dispatch
 * without guessing from shape:
 * - `"message"`/`"message_updated"` carry the full, current [MessageResponse] (small, worth
 *   pushing whole) — a new message and an edited one look the same to a client that just
 *   upserts by id.
 * - `"message_deleted"` carries [messageId] only — nothing left to serialize.
 * - `"queue_updated"` carries nothing else — the queue's own `GET` already returns the whole
 *   clinic's list in one call with no pagination, so this is just a "go re-fetch it" signal.
 * - `"patient_updated"` carries [patientId] only, never the patient itself — a `PatientResponse`
 *   carries a large opaque `clinicalData` blob not worth pushing on every edit; the client
 *   already re-fetches its patient list wholesale (see `PatientProvider`'s doc comments), this
 *   just tells it when to.
 */
@Serializable
data class RealtimeEvent(
    val type: String,
    val message: MessageResponse? = null,
    val messageId: String? = null,
    val patientId: String? = null,
)

internal val realtimeJson = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
}

/** Encodes and broadcasts a bare refresh signal (no payload beyond [type]/[patientId]) to every
 * client connected to [clinicId] — used by the queue/patient routes so their existing
 * "re-fetch the whole list" pattern gets triggered automatically instead of only on manual pull. */
suspend fun broadcastRefresh(clinicId: String, type: String, patientId: String? = null) {
    val event = realtimeJson.encodeToString(RealtimeEvent.serializer(), RealtimeEvent(type = type, patientId = patientId))
    RealtimeHub.broadcastToClinic(clinicId, event)
}
