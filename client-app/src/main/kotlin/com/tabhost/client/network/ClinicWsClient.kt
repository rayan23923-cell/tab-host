package com.tabhost.client.network

import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.protocol.ApiRoutes
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocketSession
import io.ktor.websocket.Frame
import io.ktor.websocket.readText
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch

/** Maintains the live WebSocket connection to the tablet host for realtime sync + chat. */
class ClinicWsClient(private val host: String, private val port: Int, private val device: DeviceInfo) {
    private val http = HttpClient(CIO) { install(WebSockets) }
    private var session: io.ktor.client.plugins.websocket.DefaultClientWebSocketSession? = null

    fun incoming(scope: CoroutineScope): Flow<WsEnvelope> = callbackFlow {
        val ws = http.webSocketSession(method = io.ktor.http.HttpMethod.Get, host = host, port = port, path = ApiRoutes.WEBSOCKET)
        session = ws
        ws.send(Frame.Text(WsEnvelope(type = WsType.HELLO, hello = device).encode()))

        scope.launch {
            try {
                for (frame in ws.incoming) {
                    if (frame is Frame.Text) {
                        runCatching { WsEnvelope.decode(frame.readText()) }.getOrNull()?.let { trySend(it) }
                    }
                }
            } finally {
                close()
            }
        }

        awaitClose {
            scope.launch { runCatching { ws.close() } }
        }
    }

    suspend fun send(envelope: WsEnvelope) {
        session?.send(Frame.Text(envelope.encode()))
    }

    fun shutdown() {
        http.close()
    }
}
