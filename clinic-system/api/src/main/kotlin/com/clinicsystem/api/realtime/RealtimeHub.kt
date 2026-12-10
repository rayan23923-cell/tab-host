package com.clinicsystem.api.realtime

import io.ktor.server.websocket.DefaultWebSocketServerSession
import io.ktor.websocket.Frame
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.slf4j.LoggerFactory

/**
 * In-memory registry of every client's open real-time [DefaultWebSocketServerSession], so a
 * route handler elsewhere (e.g. sending a message) can push an event straight to whoever's
 * connected — without this, a client would only find out about it on its next poll.
 *
 * Deliberately process-local rather than backed by any external pub/sub: this server runs
 * in-process on one clinic tablet (see clinic-host), with no guarantee of real internet access
 * for anything like Firebase Cloud Messaging — this LAN WebSocket *is* the notification
 * transport, not a supplement to one.
 */
object RealtimeHub {
    private val logger = LoggerFactory.getLogger(RealtimeHub::class.java)
    private val connectionsByClinic = ConcurrentHashMap<String, MutableSet<RealtimeConnection>>()

    fun register(clinicId: String, userId: String, session: DefaultWebSocketServerSession): RealtimeConnection {
        val connection = RealtimeConnection(userId, session)
        connectionsByClinic.computeIfAbsent(clinicId) { ConcurrentHashMap.newKeySet() }.add(connection)
        return connection
    }

    fun unregister(clinicId: String, connection: RealtimeConnection) {
        connectionsByClinic[clinicId]?.remove(connection)
    }

    fun countConnected(clinicId: String): Int = connectionsByClinic[clinicId]?.size ?: 0

    /** Sends [json] to every connection in [clinicId] except [excludeUserId]'s own (the sender
     * doesn't need an echo of their own broadcast). A send failure only drops that one connection
     * — its own read loop will notice the closed socket and unregister it. */
    suspend fun broadcastToClinic(clinicId: String, json: String, excludeUserId: String? = null): Int {
        val targets = connectionsByClinic[clinicId].orEmpty().filter { it.userId != excludeUserId }
        var sent = 0
        for (connection in targets) {
            runCatching { connection.send(json) }
                .onSuccess { sent++ }
                .onFailure { e -> logger.debug("Realtime broadcast to a connection failed: {}", e.toString()) }
        }
        return sent
    }

    suspend fun sendToUser(clinicId: String, userId: String, json: String): Int {
        val targets = connectionsByClinic[clinicId].orEmpty().filter { it.userId == userId }
        var sent = 0
        for (connection in targets) {
            runCatching { connection.send(json) }
                .onSuccess { sent++ }
                .onFailure { e -> logger.debug("Realtime send to user failed: {}", e.toString()) }
        }
        return sent
    }
}

/**
 * Wraps one client's session with a [Mutex] — [DefaultWebSocketServerSession.send] isn't safe to
 * call concurrently from multiple coroutines (a route handling a new message and, say, another
 * handling a queue update could both try to push to the same connection at once), and a plain
 * per-connection lock is simpler than routing every push through a single-writer channel per
 * session for the message volumes this app deals with.
 */
class RealtimeConnection(val userId: String, private val session: DefaultWebSocketServerSession) {
    private val sendMutex = Mutex()

    suspend fun send(json: String) {
        sendMutex.withLock { session.send(Frame.Text(json)) }
    }
}
