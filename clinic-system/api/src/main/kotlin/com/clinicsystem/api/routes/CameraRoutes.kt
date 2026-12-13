package com.clinicsystem.api.routes

import com.clinicsystem.api.camera.CameraCheckResult
import com.clinicsystem.api.camera.CameraCheckStep
import com.clinicsystem.api.camera.CameraDiagnostics
import com.clinicsystem.api.camera.CameraLiveStatus
import com.clinicsystem.api.camera.CameraOrderRequest
import com.clinicsystem.api.camera.CameraService
import com.clinicsystem.api.camera.CameraSource
import com.clinicsystem.api.camera.CamerasResponse
import com.clinicsystem.api.camera.DiscoveredCamera
import com.clinicsystem.api.camera.STATE_CONNECTING
import com.clinicsystem.api.camera.STATE_LIVE
import com.clinicsystem.api.camera.ServerCamera
import com.clinicsystem.api.camera.SourceStatus
import com.clinicsystem.api.camera.serverIpv4Addresses
import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json

/** Same permission as managing users: cameras are set up once by the clinic's manager. */
private const val PERMISSION_CAMERAS = "system_users"

private val liveJson = Json { encodeDefaults = true }

/**
 * Cameras relayed by the server machine (Android or Windows), so the browser version of the app,
 * which can't reach a camera's own protocol, can watch them live. Like printers, cameras belong to
 * the machine, not to one clinic.
 *
 * * `GET /api/v1/cameras` — the cameras in their order (any signed-in user).
 * * `POST /api/v1/cameras` (add/update), `DELETE /{id}`, `PUT /order`, `POST /check` (unsaved settings),
 *   `POST /discover` — the clinic manager.
 * * `POST /{id}/check` — step-by-step connection check (network, ports, picture).
 * * `GET /{id}/snapshot` — one JPEG.
 * * WebSocket `/{id}/live` — binary frames are JPEG pictures, text frames are [CameraLiveStatus].
 *   Browsers pass the access token as `?token=`; `?fps=` lowers the frame rate (slow links).
 */
fun Route.cameraRoutes(cameras: CameraService, diagnostics: CameraDiagnostics, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/cameras") {
        get {
            call.requireCameraUser(jwtService, clinicUsers)
            call.respond(cameras.listResponse())
        }

        post {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_CAMERAS)
            val camera = call.receive<ServerCamera>()
            cameraValidating { cameras.save(camera) }
            call.respond(cameras.listResponse())
        }

        put("/order") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_CAMERAS)
            cameras.reorder(call.receive<CameraOrderRequest>().ids)
            call.respond(cameras.listResponse())
        }

        delete("/{id}") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_CAMERAS)
            cameras.delete(call.parameters["id"].orEmpty())
            call.respond(cameras.listResponse())
        }

        post("/check") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_CAMERAS)
            val input = call.receive<ServerCamera>()
            // A check only needs somewhere to look: no name yet is fine, and no address is a failed step, not an error.
            if (input.address.isBlank()) {
                call.respond<CameraCheckResult>(
                    CameraCheckResult(
                        ok = false,
                        steps = listOf(
                            CameraCheckStep(
                                key = "address",
                                ok = false,
                                titleAr = "عنوان الكاميرا",
                                titleEn = "Camera address",
                                detailAr = "اكتب عنوان الكاميرا (IP)، مثل 192.168.1.1، ثم أعد الفحص.",
                                detailEn = "Type the camera's address (IP), such as 192.168.1.1, then check again.",
                            ),
                        ),
                    ),
                )
                return@post
            }
            val existing = input.id.takeIf { it.isNotBlank() }?.let { cameras.camera(it) }
            val named = if (input.name.isBlank()) input.copy(name = input.address.trim()) else input
            val camera = cameraValidating { cameras.normalize(named, existing) }
            call.respond<CameraCheckResult>(withContext(Dispatchers.IO) { diagnostics.check(camera) })
        }

        post("/discover") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_CAMERAS)
            call.respond<List<DiscoveredCamera>>(withContext(Dispatchers.IO) { diagnostics.discover() })
        }

        post("/{id}/check") {
            call.requireCameraUser(jwtService, clinicUsers)
            val camera = cameras.camera(call.parameters["id"].orEmpty())
                ?: throw AppException.NotFound("NO_CAMERA", "Camera not found")
            call.respond<CameraCheckResult>(withContext(Dispatchers.IO) { diagnostics.check(camera) })
        }

        get("/{id}/snapshot") {
            call.requireCameraUser(jwtService, clinicUsers)
            val id = call.parameters["id"].orEmpty()
            cameras.camera(id) ?: throw AppException.NotFound("NO_CAMERA", "Camera not found")
            val jpeg = cameras.snapshot(id)
                ?: throw AppException.Unavailable("NO_PICTURE", "The camera sent no picture")
            call.response.header(HttpHeaders.CacheControl, "no-store")
            call.respondBytes(jpeg, ContentType.Image.JPEG)
        }

        webSocket("/{id}/live") {
            try {
                val queryToken = call.request.queryParameters["token"]
                val principal = if (call.request.headers[HttpHeaders.Authorization] == null && !queryToken.isNullOrBlank()) {
                    jwtService.verifyAccessToken(queryToken)
                        ?: throw AppException.Unauthorized(message = "Access token is invalid or expired")
                } else {
                    call.authenticate(jwtService)
                }
                val user = clinicUsers.findById(principal.userId)
                    ?: throw AppException.Unauthorized(message = "Account no longer exists")
                if (!user.isActive) throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
            } catch (e: AppException) {
                close(CloseReason(CloseReason.Codes.VIOLATED_POLICY, e.message))
                return@webSocket
            }

            val id = call.parameters["id"].orEmpty()
            var camera = cameras.camera(id)
            if (camera == null || !camera.enabled) {
                close(CloseReason(CloseReason.Codes.CANNOT_ACCEPT, "NO_CAMERA"))
                return@webSocket
            }
            val wantedFps = call.request.queryParameters["fps"]?.toIntOrNull()
            // A viewer that sends "ack" for each picture it receives gets at most [ACK_WINDOW] pictures on the
            // way at once, so pictures never pile up in the network to arrive later in a burst. Older apps
            // don't ack and keep the plain stream.
            val ackMode = call.request.queryParameters["ack"] == "1"
            val inFlight = MutableStateFlow(0)
            val current = AtomicReference(cameras.acquire(camera))
            val sentThisSecond = AtomicInteger()
            // One frame on its way at a time: a viewer on a slow link gets the newest picture when it is ready
            // for one, instead of a queue of old ones that keeps growing (the lag and the bursts).
            val sending = Mutex()
            try {
                coroutineScope {
                    // The viewer only sends acks; this also notices when it leaves.
                    val reader = launch {
                        for (frame in incoming) {
                            if (ackMode && frame is Frame.Text) inFlight.update { (it - 1).coerceAtLeast(0) }
                        }
                    }
                    launch {
                        var fps = 0
                        var windowStart = System.currentTimeMillis()
                        var lastStatus: CameraLiveStatus? = null
                        var lastStatusAt = 0L
                        while (isActive) {
                            val now = System.currentTimeMillis()
                            if (now - windowStart >= 1000) {
                                fps = sentThisSecond.getAndSet(0)
                                windowStart = now
                            }
                            val source = current.get()
                            val f = source.frame.value
                            val st = source.status.value.toLive(fps, staleFrame = f != null && now - f.atMillis > STALE_FRAME_MILLIS)
                            if (st != lastStatus || now - lastStatusAt >= 1000) {
                                sending.withLock { outgoing.send(Frame.Text(liveJson.encodeToString(CameraLiveStatus.serializer(), st))) }
                                lastStatus = st
                                lastStatusAt = now
                            }
                            delay(200)
                        }
                    }
                    var lastSeq = 0L
                    var lastSentAt = 0L
                    while (isActive && !reader.isCompleted) {
                        var source = current.get()
                        if (!source.isRunning) {
                            // Settings changed (or the reader stopped): continue with a fresh reader.
                            cameras.release(id, source)
                            camera = cameras.camera(id)
                            val c = camera
                            if (c == null || !c.enabled) break
                            source = cameras.acquire(c)
                            current.set(source)
                            lastSeq = 0L
                        }
                        // Wait until the viewer has room for another picture; then the newest one is sent,
                        // and the ones that came meanwhile are skipped instead of queued.
                        if (ackMode && inFlight.value >= ACK_WINDOW) {
                            withTimeoutOrNull(500) { inFlight.first { it < ACK_WINDOW } } ?: continue
                        }
                        // Wait for a picture newer than the last one sent, without polling.
                        val f = withTimeoutOrNull(500) { source.frame.first { it != null && it.seq != lastSeq } } ?: continue
                        val cap = (wantedFps ?: source.camera.maxFps).coerceIn(1, source.camera.maxFps.coerceIn(1, 30))
                        if (System.currentTimeMillis() - lastSentAt < minFrameGapMillis(cap)) {
                            // Too soon for this viewer's rate: skip this picture and wait for the next one.
                            lastSeq = f.seq
                            continue
                        }
                        if (ackMode) inFlight.update { it + 1 }
                        sending.withLock {
                            outgoing.send(Frame.Binary(true, f.jpeg))
                            flush()
                        }
                        lastSeq = f.seq
                        lastSentAt = System.currentTimeMillis()
                        sentThisSecond.incrementAndGet()
                    }
                    coroutineContext.cancelChildren()
                }
            } finally {
                cameras.release(id, current.get())
            }
        }
    }
}

/**
 * Shortest gap between two pictures for a viewer limited to [fps]. It is a little under one frame
 * period so that a camera whose own frames come at slightly uneven times still gives an even [fps]
 * (a strict 1/fps gap would skip every other frame of a 30 fps camera at random and look jerky).
 */
internal fun minFrameGapMillis(fps: Int): Long = (1000L * 3) / (4L * fps.coerceIn(1, 30))

/**
 * Pictures a viewer that acks may have on the way at once. Three cover Wi-Fi's usual hiccups at 30 fps
 * (about 0.1 s) without letting a slow link queue seconds of old pictures.
 */
internal const val ACK_WINDOW = 3

/**
 * A picture this old while the reader still says "live" means the reader is stuck: show reconnecting.
 * Readers notice a lost camera themselves well before this; a camera held still may legitimately send
 * nothing new for several seconds, and its last picture is still the right one to show.
 */
private const val STALE_FRAME_MILLIS = 20_000L

private fun SourceStatus.toLive(fps: Int, staleFrame: Boolean): CameraLiveStatus {
    // A live reader whose newest picture is old has stopped getting pictures; show it as reconnecting.
    val shownState = if (state == STATE_LIVE && staleFrame) STATE_CONNECTING else state
    return CameraLiveStatus(
        state = shownState,
        code = code,
        messageAr = messageAr,
        messageEn = messageEn,
        fps = if (shownState == STATE_LIVE) fps else 0,
        photoPresses = photoPresses,
        battery = battery,
    )
}

private fun CameraService.listResponse() = CamerasResponse(
    cameras = responses(),
    serverAddresses = serverIpv4Addresses().map { it.hostAddress },
)

private inline fun <T> cameraValidating(block: () -> T): T = try {
    block()
} catch (e: IllegalArgumentException) {
    throw AppException.Validation("INVALID_CAMERA", e.message ?: "Invalid camera")
}

private suspend fun ApplicationCall.requireCameraUser(jwtService: JwtService, clinicUsers: ClinicUserRepository): ClinicUser {
    val principal = authenticate(jwtService)
    val user = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!user.isActive) throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    return user
}
