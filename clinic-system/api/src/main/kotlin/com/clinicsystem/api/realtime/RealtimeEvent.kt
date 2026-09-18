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
 * - `"case_shared"` is that same "go re-fetch" signal plus just enough inline data
 *   ([patientId]/[patientName]/[sharedByName]/[sharedWithDoctorIds]) for a client whose own id is
 *   in [sharedWithDoctorIds] to raise a local "Dr. X shared a case with you" notification
 *   immediately, without waiting on — or depending on the timing of — the list re-fetch.
 */
@Serializable
data class RealtimeEvent(
    val type: String,
    val message: MessageResponse? = null,
    val messageId: String? = null,
    val patientId: String? = null,
    val patientName: String? = null,
    val sharedByName: String? = null,
    val sharedWithDoctorIds: List<String>? = null,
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

/** Broadcasts a `"case_shared"` event to every client in [clinicId] — everyone re-fetches their
 * patient list exactly as they would for a plain [broadcastRefresh]`("patient_updated", ...)`,
 * but a client whose own doctor id is in [sharedWithDoctorIds] also has enough inline data
 * ([patientName]/[sharedByName]) to raise a "shared with you" notification immediately, rather
 * than diffing the old and new list after the fact. */
suspend fun broadcastCaseShared(
    clinicId: String,
    patientId: String,
    patientName: String,
    sharedByName: String,
    sharedWithDoctorIds: List<String>,
) {
    val event = realtimeJson.encodeToString(
        RealtimeEvent.serializer(),
        RealtimeEvent(
            type = "case_shared",
            patientId = patientId,
            patientName = patientName,
            sharedByName = sharedByName,
            sharedWithDoctorIds = sharedWithDoctorIds,
        ),
    )
    RealtimeHub.broadcastToClinic(clinicId, event)
}
