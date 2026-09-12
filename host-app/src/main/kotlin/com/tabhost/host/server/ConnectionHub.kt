package com.tabhost.host.server

import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import io.ktor.websocket.WebSocketSession
import io.ktor.websocket.Frame
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Tracks connected client/TV sessions and fans out envelopes to all of them. */
class ConnectionHub {
    private data class Connection(val session: WebSocketSession, val device: DeviceInfo)

    private val mutex = Mutex()
    private val connections = mutableMapOf<String, Connection>()

    suspend fun register(device: DeviceInfo, session: WebSocketSession) {
        mutex.withLock { connections[device.deviceId] = Connection(session, device) }
        broadcastPresence()
    }

    suspend fun unregister(deviceId: String) {
        mutex.withLock { connections.remove(deviceId) }
        broadcastPresence()
    }

    suspend fun broadcast(envelope: WsEnvelope, exceptDeviceId: String? = null) {
        val text = envelope.encode()
        val targets = mutex.withLock { connections.values.toList() }
        for (connection in targets) {
            if (connection.device.deviceId == exceptDeviceId) continue
            runCatching { connection.session.send(Frame.Text(text)) }
        }
    }

    private suspend fun broadcastPresence() {
        val devices = mutex.withLock { connections.values.map { it.device } }
        broadcast(WsEnvelope(type = WsType.PRESENCE_UPDATE, presence = devices))
    }
}
