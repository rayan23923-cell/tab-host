package com.clinicsystem.api.camera

import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import org.slf4j.LoggerFactory

/**
 * The cameras the server machine relays to the browser (and to any app that prefers the server's
 * copy). Settings live in `cameras.json` next to the database, like `printers.json`, so they move
 * with that folder's backups and survive updates.
 *
 * A camera is only read while someone watches it: the first viewer starts it, and it stops a little
 * after the last viewer leaves, so an idle server sends nothing to the cameras.
 */
class CameraService(
    private val dataDir: File,
    private val idleStopMillis: Long = 15_000,
    private val sourceFactory: (ServerCamera) -> CameraSource = CameraSource::create,
) {
    private val logger = LoggerFactory.getLogger(CameraService::class.java)
    private val json = Json { ignoreUnknownKeys = true; prettyPrint = true; encodeDefaults = true }
    private val file = File(dataDir, "cameras.json")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    @Volatile private var cached: CameraSettings? = null

    private class Entry(val source: CameraSource) {
        var viewers = 0
        var stopJob: Job? = null
    }

    private val entries = HashMap<String, Entry>()

    @Synchronized
    fun settings(): CameraSettings {
        cached?.let { return it }
        val loaded = runCatching {
            if (file.exists()) json.decodeFromString(CameraSettings.serializer(), file.readText()) else CameraSettings()
        }.onFailure { logger.warn("cameras.json could not be read: {}", it.message) }.getOrDefault(CameraSettings())
        cached = loaded
        return loaded
    }

    @Synchronized
    private fun write(s: CameraSettings) {
        dataDir.mkdirs()
        val tmp = File(dataDir, "cameras.json.tmp")
        tmp.writeText(json.encodeToString(CameraSettings.serializer(), s))
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        }
        cached = s
    }

    fun camera(id: String): ServerCamera? = settings().cameras.firstOrNull { it.id == id }

    /** Checks and tidies what a client sent; throws [IllegalArgumentException] with a reason. */
    fun normalize(input: ServerCamera, existing: ServerCamera? = null): ServerCamera {
        val name = input.name.trim()
        require(name.isNotEmpty()) { "Camera name is required" }
        require(input.kind in CAMERA_KINDS) { "Unknown camera type: ${input.kind}" }
        val address = input.address.trim()
        require(address.isNotEmpty()) { "Camera address is required" }
        require(input.port == 0 || input.port in 1..65535) { "Port must be between 1 and 65535" }
        return input.copy(
            name = name.take(60),
            address = address.take(200),
            path = input.path.trim().take(300),
            username = input.username.trim().take(100),
            // An empty password from the settings screen means "keep the one already saved".
            password = if (input.password.isEmpty() && existing != null && input.username == existing.username) existing.password else input.password.take(200),
            maxFps = input.maxFps.coerceIn(1, 30),
        )
    }

    /** Adds a camera (blank id) or updates one; returns the saved camera. A changed camera restarts for its viewers. */
    fun save(input: ServerCamera): ServerCamera {
        val s = settings()
        val existing = s.cameras.firstOrNull { it.id == input.id && input.id.isNotBlank() }
        val camera = normalize(input, existing).let { if (existing == null) it.copy(id = UUID.randomUUID().toString()) else it }
        val list = if (existing == null) s.cameras + camera else s.cameras.map { if (it.id == camera.id) camera else it }
        write(s.copy(cameras = list))
        restart(camera.id)
        return camera
    }

    fun delete(id: String) {
        val s = settings()
        write(s.copy(cameras = s.cameras.filterNot { it.id == id }))
        synchronized(this) { entries.remove(id)?.let { it.stopJob?.cancel(); it.source.stop() } }
    }

    /** Puts the cameras in the order of [ids]; cameras not named keep their place after them. */
    fun reorder(ids: List<String>) {
        val s = settings()
        val byId = s.cameras.associateBy { it.id }
        val ordered = ids.mapNotNull { byId[it] }.distinctBy { it.id }
        write(s.copy(cameras = ordered + s.cameras.filter { it.id !in ordered.map { o -> o.id } }))
    }

    fun responses(): List<CameraResponse> = settings().cameras.mapIndexed { i, c -> c.toResponse(i + 1) }

    // ── Live sources ─────────────────────────────────────────────────────────

    /** Starts (or joins) reading [camera]; pair every call with [release]. */
    @Synchronized
    fun acquire(camera: ServerCamera): CameraSource {
        var entry = entries[camera.id]
        if (entry != null && entry.source.camera != camera) {
            entry.stopJob?.cancel()
            entry.source.stop()
            entries.remove(camera.id)
            entry = null
        }
        val e = entry ?: Entry(sourceFactory(camera)).also { entries[camera.id] = it }
        e.viewers++
        e.stopJob?.cancel()
        e.stopJob = null
        e.source.start()
        return e.source
    }

    @Synchronized
    fun release(id: String, source: CameraSource) {
        val e = entries[id] ?: return
        if (e.source !== source) return
        e.viewers = (e.viewers - 1).coerceAtLeast(0)
        if (e.viewers == 0) {
            e.stopJob?.cancel()
            e.stopJob = scope.launch {
                delay(idleStopMillis)
                synchronized(this@CameraService) {
                    if (e.viewers == 0 && entries[id] === e) {
                        e.source.stop()
                        entries.remove(id)
                    }
                }
            }
        }
    }

    /** The source being read right now for [id], if anyone is watching it. */
    @Synchronized
    fun running(id: String): CameraSource? = entries[id]?.source?.takeIf { it.isRunning }

    /**
     * After a settings change the old reader stops; its viewers notice ([CameraSource.isRunning] false)
     * and acquire again, which starts a reader with the new settings.
     */
    @Synchronized
    private fun restart(id: String) {
        val e = entries.remove(id) ?: return
        e.stopJob?.cancel()
        e.source.stop()
    }

    /** Latest picture of [id] for a single snapshot request; waits up to [waitMillis] for the first one. */
    suspend fun snapshot(id: String, waitMillis: Long = 6000): ByteArray? {
        val camera = camera(id) ?: return null
        val source = acquire(camera)
        try {
            val until = System.currentTimeMillis() + waitMillis
            while (System.currentTimeMillis() < until) {
                source.frame.value?.let { return it.jpeg }
                delay(100)
            }
            return null
        } finally {
            release(id, source)
        }
    }

    fun shutdown() {
        synchronized(this) {
            entries.values.forEach { it.stopJob?.cancel(); it.source.stop() }
            entries.clear()
        }
    }
}
