package com.clinicsystem.api.realtime

import com.clinicsystem.api.dto.MessageResponse
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Envelope for everything pushed over the real-time WebSocket — `type` lets the client dispatch
 * without guessing from shape. Only "message" exists today; a future event (e.g. a queue update)
 * would add its own nullable field here the same way. */
@Serializable
data class RealtimeEvent(
    val type: String,
    val message: MessageResponse? = null,
)

internal val realtimeJson = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
}
