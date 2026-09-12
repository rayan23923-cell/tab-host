package com.tabhost.tv.network

import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.protocol.ApiRoutes
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocketSession
import io.ktor.http.HttpMethod
import io.ktor.websocket.Frame
import io.ktor.websocket.readText
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch

/** Read-only WebSocket connection: the TV only ever receives envelopes, it never writes clinic data. */
class TvWsClient(private val host: String, private val port: Int, private val device: DeviceInfo) {
    private val http = HttpClient(CIO) { install(WebSockets) }

    fun incoming(scope: CoroutineScope): Flow<WsEnvelope> = callbackFlow {
        val ws = http.webSocketSession(method = HttpMethod.Get, host = host, port = port, path = ApiRoutes.WEBSOCKET)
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

        awaitClose { scope.launch { runCatching { ws.close() } } }
    }

    fun shutdown() = http.close()
}
