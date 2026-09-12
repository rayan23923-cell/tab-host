package com.tabhost.shared.protocol

import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.ChatMessage
import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.model.FileMeta
import com.tabhost.shared.model.Patient
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Single envelope type sent over the WebSocket in both directions.
 * Exactly one payload field is non-null, matching [type].
 */
@Serializable
data class WsEnvelope(
    val type: WsType,
    val hello: DeviceInfo? = null,
    val patient: Patient? = null,
    val appointment: Appointment? = null,
    val chatMessage: ChatMessage? = null,
    val fileMeta: FileMeta? = null,
    val presence: List<DeviceInfo>? = null,
    val error: String? = null,
) {
    fun encode(): String = json.encodeToString(serializer(), this)

    companion object {
        val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
        }

        fun decode(text: String): WsEnvelope = json.decodeFromString(serializer(), text)
    }
}

@Serializable
enum class WsType {
    HELLO,
    PATIENT_UPSERT,
    APPOINTMENT_UPSERT,
    CHAT_MESSAGE,
    FILE_ADDED,
    PRESENCE_UPDATE,
    ERROR,
}
