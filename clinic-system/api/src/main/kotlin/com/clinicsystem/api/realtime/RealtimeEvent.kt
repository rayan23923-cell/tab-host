package com.clinicsystem.api.realtime

import com.clinicsystem.api.dto.MessageResponse
import com.clinicsystem.api.push.NtfyPush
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
 * - `"queue_called"` is sent whenever a ticket is called (the call button or "call next" at a
 *   window). It carries the ticket ([entryId]/[sequenceNumber]/[patientName]/[windowId]) and who
 *   pressed it ([sourceUserId]) so every device set to announce calls — a TV screen in a browser
 *   included — can speak it, without the LAN-only RemoteSyncService socket.
 * - `"notification"` is a plain server notification ([title]/[body], optional [kind]) that the
 *   client shows as a system/browser notification. [targetUserIds] null means everyone in the
 *   clinic; otherwise only those users' devices receive it (see [sendNotification]).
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
    val entryId: String? = null,
    val sequenceNumber: Int? = null,
    val windowId: String? = null,
    val sourceUserId: String? = null,
    val title: String? = null,
    val body: String? = null,
    val kind: String? = null,
    val targetUserIds: List<String>? = null,
    val sentAt: String? = null,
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
    NtfyPush.send("مشاركة ملف مريض", "$sharedByName: $patientName", "open_file_folder")
}

/** Broadcasts a `"queue_called"` event to every client of [clinicId] — see [RealtimeEvent]. */
suspend fun broadcastQueueCalled(
    clinicId: String,
    entryId: String,
    sequenceNumber: Int,
    patientName: String,
    windowId: String?,
    sourceUserId: String,
) {
    val event = realtimeJson.encodeToString(
        RealtimeEvent.serializer(),
        RealtimeEvent(
            type = "queue_called",
            entryId = entryId,
            sequenceNumber = sequenceNumber,
            patientName = patientName,
            windowId = windowId,
            sourceUserId = sourceUserId,
            sentAt = java.time.Instant.now().toString(),
        ),
    )
    RealtimeHub.broadcastToClinic(clinicId, event)
}

/**
 * Pushes a `"notification"` event over the realtime socket: to every device of the clinic when
 * [targetUserIds] is null/empty, otherwise only to those users' devices. Returns how many open
 * connections it went to (0 = nobody online to receive it right now).
 *
 * Also goes out through ntfy when the clinic turned it on. [serverMadeTitle] marks a fixed title
 * written by this server; any other title is someone's own text and counts as details there.
 */
suspend fun sendNotification(
    clinicId: String,
    title: String,
    body: String,
    kind: String? = null,
    targetUserIds: List<String>? = null,
    sourceUserId: String? = null,
    patientName: String? = null,
    excludeUserId: String? = null,
    serverMadeTitle: Boolean = false,
): Int {
    val targets = targetUserIds?.filter { it.isNotBlank() }?.distinct().orEmpty()
    val event = realtimeJson.encodeToString(
        RealtimeEvent.serializer(),
        RealtimeEvent(
            type = "notification",
            title = title,
            body = body,
            kind = kind,
            targetUserIds = targets.ifEmpty { null },
            sourceUserId = sourceUserId,
            patientName = patientName,
            sentAt = java.time.Instant.now().toString(),
        ),
    )
    if (serverMadeTitle) {
        NtfyPush.send(title, body, NTFY_TAGS[kind] ?: "bell")
    } else {
        NtfyPush.send("إشعار من العيادة", listOf(title, body).filter { it.isNotBlank() }.joinToString("\n"), "bell")
    }
    return if (targets.isEmpty()) {
        RealtimeHub.broadcastToClinic(clinicId, event, excludeUserId = excludeUserId)
    } else {
        targets.sumOf { RealtimeHub.sendToUser(clinicId, it, event) }
    }
}

/**
 * Server-made notifications for the clinic's request workflows (lab, x-ray, pharmacy). They used
 * to come only from Firestore listeners, which never fire on the clinic's offline LAN and never
 * reached the browser version; now the server pushes them itself. [kind] matches the app's own
 * notification settings (`NotificationControlProvider`), which decide whether a device shows it.
 */
suspend fun notifyNewRequest(clinicId: String, kind: String, title: String, patientName: String, callerId: String) {
    runCatching {
        sendNotification(
            clinicId = clinicId,
            title = title,
            body = patientName,
            kind = kind,
            sourceUserId = callerId,
            patientName = patientName,
            excludeUserId = callerId,
            serverMadeTitle = true,
        )
    }
}

/** "Result ready" for the doctor who asked for it — only sent when the status actually changes to done. */
suspend fun notifyResultReady(
    clinicId: String,
    title: String,
    patientName: String,
    oldStatus: String,
    newStatus: String,
    requestedByUserId: String?,
    callerId: String,
) {
    if (requestedByUserId.isNullOrBlank() || requestedByUserId == callerId) return
    if (oldStatus == newStatus) return
    if (newStatus.lowercase() !in DONE_STATUSES) return
    runCatching {
        sendNotification(
            clinicId = clinicId,
            title = title,
            body = patientName,
            kind = "result_ready",
            targetUserIds = listOf(requestedByUserId),
            sourceUserId = callerId,
            patientName = patientName,
            serverMadeTitle = true,
        )
    }
}

/** ntfy shows these as an emoji before the title. */
private val NTFY_TAGS = mapOf(
    "lab_request" to "test_tube",
    "xray_request" to "bone",
    "pharmacy_request" to "pill",
    "result_ready" to "white_check_mark",
)

private val DONE_STATUSES = setOf("completed", "complete", "done", "ready", "dispensed")
