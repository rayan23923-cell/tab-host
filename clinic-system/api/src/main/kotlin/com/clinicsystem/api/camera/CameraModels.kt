package com.clinicsystem.api.camera

import kotlinx.serialization.Serializable

/** ANESOK-401 WiFi dental camera, reached over its own UDP protocol. */
const val KIND_ANESOK = "anesok"

/** Any camera with a motion-JPEG HTTP address (multipart/x-mixed-replace). */
const val KIND_MJPEG = "mjpeg"

/** Any camera with a still-picture HTTP address, fetched again and again. */
const val KIND_SNAPSHOT = "snapshot"

val CAMERA_KINDS = listOf(KIND_ANESOK, KIND_MJPEG, KIND_SNAPSHOT)

/**
 * A camera the server machine relays to the browser, as the clinic set it up. The list order is the
 * order the cameras appear in (camera 1, camera 2, ...).
 */
@Serializable
data class ServerCamera(
    val id: String = "",
    val name: String,
    val kind: String = KIND_ANESOK,
    /** IP address or host name (for http kinds a whole `http://` address is accepted too). */
    val address: String = Anesok.DEFAULT_IP,
    /** ANESOK: the video command port (10006). HTTP kinds: the web port (80 by default). */
    val port: Int = 0,
    /** HTTP kinds: the path after the port, e.g. `/video` or `/snapshot.jpg`. */
    val path: String = "",
    val username: String = "",
    /** Never sent back to clients; see [CameraResponse.hasPassword]. */
    val password: String = "",
    /** Highest frame rate sent to one viewer (1..30). */
    val maxFps: Int = 15,
    val enabled: Boolean = true,
) {
    val effectivePort: Int
        get() = when {
            port in 1..65535 -> port
            kind == KIND_ANESOK -> Anesok.VIDEO_PORT
            else -> httpUrlPort() ?: 80
        }

    private fun httpUrlPort(): Int? = if (address.startsWith("http", ignoreCase = true)) {
        runCatching { java.net.URI(address).port.takeIf { it > 0 } }.getOrNull()
    } else {
        null
    }

    /** Host part only (for http kinds the address may be a whole URL). */
    val host: String
        get() = if (address.startsWith("http", ignoreCase = true)) {
            runCatching { java.net.URI(address).host }.getOrNull() ?: address
        } else {
            address.substringBefore('/').substringBefore(':').trim()
        }

    /** HTTP kinds: the address the server reads frames from. */
    fun httpUrl(): String {
        if (address.startsWith("http", ignoreCase = true)) {
            if (path.isBlank()) return address
            return address.trimEnd('/') + "/" + path.trimStart('/')
        }
        val p = path.trim().let { if (it.isEmpty()) "/" else if (it.startsWith("/")) it else "/$it" }
        return "http://$host:$effectivePort$p"
    }
}

@Serializable
data class CameraSettings(val cameras: List<ServerCamera> = emptyList())

/** A camera as clients see it: everything but the password. */
@Serializable
data class CameraResponse(
    val id: String,
    val name: String,
    val kind: String,
    val address: String,
    val port: Int,
    val path: String,
    val username: String,
    val hasPassword: Boolean,
    val maxFps: Int,
    val enabled: Boolean,
    val order: Int,
)

fun ServerCamera.toResponse(order: Int) = CameraResponse(
    id = id, name = name, kind = kind, address = address, port = effectivePort, path = path,
    username = username, hasPassword = password.isNotEmpty(), maxFps = maxFps, enabled = enabled, order = order,
)

@Serializable
data class CamerasResponse(
    val cameras: List<CameraResponse>,
    val kinds: List<String> = CAMERA_KINDS,
    /** The server machine's own IPv4 addresses, so the settings screen can tell which networks it is on. */
    val serverAddresses: List<String> = emptyList(),
)

@Serializable
data class CameraOrderRequest(val ids: List<String>)

/** One line of a connection check. [ok] null = skipped / only informative. */
@Serializable
data class CameraCheckStep(
    val key: String,
    val ok: Boolean?,
    val titleAr: String,
    val titleEn: String,
    val detailAr: String,
    val detailEn: String,
)

@Serializable
data class CameraCheckResult(
    val ok: Boolean,
    val steps: List<CameraCheckStep>,
    /** For http kinds: open ports found on the camera's host while looking for the right one. */
    val openPorts: List<Int> = emptyList(),
)

@Serializable
data class DiscoveredCamera(
    val kind: String,
    val address: String,
    val port: Int,
    val detailAr: String,
    val detailEn: String,
)

/** Status pushed to a live viewer as a text frame, about once a second and on every change. */
@Serializable
data class CameraLiveStatus(
    val type: String = "status",
    /** connecting | live | error */
    val state: String,
    val code: String? = null,
    val messageAr: String? = null,
    val messageEn: String? = null,
    val fps: Int = 0,
    /** ANESOK: photo key presses on the camera since the stream started (the viewer captures on each increase). */
    val photoPresses: Int = 0,
    val battery: Int? = null,
)
