package com.clinicsystem.api.camera

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.ConnectException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.NoRouteToHostException
import java.net.Proxy
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.slf4j.LoggerFactory

class LiveFrame(val seq: Long, val jpeg: ByteArray, val atMillis: Long = System.currentTimeMillis())

const val STATE_CONNECTING = "connecting"
const val STATE_LIVE = "live"
const val STATE_ERROR = "error"

data class SourceStatus(
    val state: String,
    val code: String? = null,
    val messageAr: String? = null,
    val messageEn: String? = null,
    val photoPresses: Int = 0,
    val battery: Int? = null,
)

/**
 * Reads one camera on its own thread and keeps only its newest whole JPEG frame ("latest wins"), so
 * any number of viewers can share it and a slow viewer never slows the camera down.
 */
abstract class CameraSource(val camera: ServerCamera) {
    private val frameFlow = MutableStateFlow<LiveFrame?>(null)
    val frame: StateFlow<LiveFrame?> = frameFlow.asStateFlow()
    protected val statusFlow = MutableStateFlow(SourceStatus(STATE_CONNECTING))
    val status: StateFlow<SourceStatus> = statusFlow.asStateFlow()
    private val seq = AtomicLong()

    @Volatile
    protected var running = false
    private var thread: Thread? = null

    protected fun publish(jpeg: ByteArray) {
        frameFlow.value = LiveFrame(seq.incrementAndGet(), jpeg)
        val s = statusFlow.value
        if (s.state != STATE_LIVE) statusFlow.value = s.copy(state = STATE_LIVE, code = null, messageAr = null, messageEn = null)
    }

    protected fun fail(code: String, ar: String, en: String) {
        statusFlow.value = statusFlow.value.copy(state = STATE_ERROR, code = code, messageAr = ar, messageEn = en)
    }

    protected fun connecting(code: String? = null, ar: String? = null, en: String? = null) {
        statusFlow.value = statusFlow.value.copy(state = STATE_CONNECTING, code = code, messageAr = ar, messageEn = en)
    }

    @Synchronized
    fun start() {
        if (running) return
        running = true
        thread = Thread({
            try {
                run()
            } catch (e: Throwable) {
                LoggerFactory.getLogger(CameraSource::class.java).warn("Camera {} stopped: {}", camera.name, e.toString())
            }
        }, "camera-${camera.id}").apply {
            isDaemon = true
            // The camera keeps sending whether or not we read; a reader that falls behind (other work on a
            // busy server, such as a tablet also showing the browser) loses whole pictures, which shows as stutter.
            priority = Thread.MAX_PRIORITY
            start()
        }
    }

    @Synchronized
    fun stop() {
        running = false
        onStop()
        thread?.interrupt()
        thread = null
    }

    val isRunning: Boolean get() = running

    protected abstract fun run()

    protected open fun onStop() {}

    protected fun sleepWhileRunning(millis: Long) {
        val until = System.currentTimeMillis() + millis
        while (running && System.currentTimeMillis() < until) {
            try {
                Thread.sleep(minOf(200L, until - System.currentTimeMillis()).coerceAtLeast(1))
            } catch (_: InterruptedException) {
                return
            }
        }
    }

    companion object {
        fun create(camera: ServerCamera): CameraSource = when (camera.kind) {
            KIND_ANESOK -> AnesokSource(camera)
            else -> HttpCameraSource(camera)
        }
    }
}

/** The server's IPv4 addresses on its working network cards (loopback left out). */
fun serverIpv4Addresses(): List<Inet4Address> = runCatching {
    NetworkInterface.getNetworkInterfaces().toList()
        .filter { runCatching { it.isUp && !it.isLoopback }.getOrDefault(false) }
        .flatMap { it.inetAddresses.toList() }
        .filterIsInstance<Inet4Address>()
        .filter { !it.isLoopbackAddress && !it.isLinkLocalAddress }
}.getOrDefault(emptyList())

/** The server's own address on the same /24 as [target], or null when the server is not on that network. */
fun localAddressOnSameNetwork(target: InetAddress): Inet4Address? {
    val t = (target as? Inet4Address)?.address ?: return null
    return serverIpv4Addresses().firstOrNull { a ->
        val r = a.address
        r[0] == t[0] && r[1] == t[1] && r[2] == t[2]
    }
}

/**
 * The camera pushes its heartbeat (key presses, battery) to UDP 10007 of whoever streams it. Only one
 * socket on the machine receives those datagrams, so all ANESOK cameras share this one listener,
 * which hands each datagram to the camera it came from.
 */
object AnesokHeartbeat {
    private val logger = LoggerFactory.getLogger(AnesokHeartbeat::class.java)
    private class Sub(val ip: String, val onData: (ByteArray, Int) -> Unit)
    private val subs = CopyOnWriteArrayList<Sub>()
    @Volatile private var socket: DatagramSocket? = null
    @Volatile var lastError: String? = null
        private set

    val isListening: Boolean get() = socket != null

    @Synchronized
    fun subscribe(ip: String, onData: (ByteArray, Int) -> Unit): AutoCloseable {
        val sub = Sub(ip, onData)
        subs.add(sub)
        ensureSocket()
        return AutoCloseable { unsubscribe(sub) }
    }

    @Synchronized
    private fun unsubscribe(sub: Sub) {
        subs.remove(sub)
        if (subs.isEmpty()) {
            socket?.close()
            socket = null
        }
    }

    /** Whether the port can be used right now (true while this server already listens on it). */
    @Synchronized
    fun probe(): Boolean {
        if (socket != null) return true
        return try {
            open().close()
            true
        } catch (e: Exception) {
            lastError = e.message
            false
        }
    }

    private fun open(): DatagramSocket = DatagramSocket(null).apply {
        reuseAddress = true
        bind(InetSocketAddress(Anesok.HEARTBEAT_PORT))
    }

    private fun ensureSocket() {
        if (socket != null) return
        val s = try {
            open()
        } catch (e: Exception) {
            lastError = e.message
            logger.warn("Camera button port {} is not available: {}", Anesok.HEARTBEAT_PORT, e.message)
            return
        }
        lastError = null
        socket = s
        Thread({
            val buf = ByteArray(512)
            while (socket === s) {
                val p = DatagramPacket(buf, buf.size)
                try {
                    s.receive(p)
                } catch (_: Exception) {
                    break
                }
                val from = p.address?.hostAddress ?: continue
                for (sub in subs) if (sub.ip == from) runCatching { sub.onData(buf, p.length) }
            }
        }, "camera-heartbeat").apply {
            isDaemon = true
            start()
        }
    }
}

/**
 * How long a camera may send no picture (and, for ANESOK, no heartbeat either) before the picture is
 * shown as reconnecting. A still camera sends few pictures, so this is well above one frame's gap.
 */
const val LOST_AFTER_MILLIS = 8000L

/** ANESOK-401: tells the camera to stream to a socket of ours and joins the datagrams into frames. */
class AnesokSource(
    camera: ServerCamera,
    /** The server's address on the camera's network (a seam for tests on loopback). */
    private val localAddressFor: (InetAddress) -> Inet4Address? = ::localAddressOnSameNetwork,
) : CameraSource(camera) {
    @Volatile private var socket: DatagramSocket? = null
    private var heartbeat: AutoCloseable? = null
    private var lastPhotoCounter: Int? = null

    /** When the camera's last heartbeat (about one a second while it streams to us) arrived. */
    @Volatile private var lastHeartbeat = 0L

    override fun run() {
        val ip = try {
            InetAddress.getByName(camera.host)
        } catch (e: UnknownHostException) {
            fail("BAD_ADDRESS", "عنوان الكاميرا غير صحيح: ${camera.host}", "The camera address is not valid: ${camera.host}")
            return
        }
        heartbeat = AnesokHeartbeat.subscribe(ip.hostAddress) { d, n -> onHeartbeat(d, n) }
        val assembler = AnesokFrameAssembler()
        val buf = ByteArray(2048)
        var counter = 0
        var lastVideo = 0L
        var lastSend = 0L
        val startedAt = System.currentTimeMillis()
        try {
            while (running) {
                val local = localAddressFor(ip)
                if (local == null) {
                    fail(
                        "NO_CAMERA_NETWORK",
                        "جهاز السيرفر غير متصل بشبكة الكاميرا (${Anesok.SSID_PREFIX}-…). وصّل السيرفر بواي فاي الكاميرا أو بقطعة واي فاي ثانية، ثم يتصل البث وحده.",
                        "The server machine is not on the camera's Wi-Fi (${Anesok.SSID_PREFIX}-…). Join it (or a second Wi-Fi adapter) and the stream connects by itself.",
                    )
                    socket?.close()
                    socket = null
                    sleepWhileRunning(2000)
                    continue
                }
                var s = socket
                if (s == null) {
                    s = DatagramSocket(0)
                    runCatching { s.receiveBufferSize = 4 * 1024 * 1024 }
                    s.soTimeout = 500
                    socket = s
                }
                val now = System.currentTimeMillis()
                val quiet = now - lastVideo
                // The camera sends few or no pictures while nothing in front of it changes. Its heartbeat
                // keeps coming, so a quiet camera with a heartbeat is still streaming to us: keep the last
                // picture on screen and don't treat the pause as a lost connection (that made the picture
                // flicker to "connecting" and the frame rate swing whenever the camera was held still).
                val idleButAlive = lastVideo != 0L && now - lastHeartbeat < 3000
                val resendAfter = if (idleButAlive) 10_000L else 3000L
                if (quiet > resendAfter && now - lastSend > 1000) {
                    try {
                        val packet = Anesok.startVideo(counter++ and 0xFFFF, s.localPort, local.address)
                        s.send(DatagramPacket(packet, packet.size, ip, camera.effectivePort))
                    } catch (_: IOException) {
                        // Wi-Fi blip; the next round tries again.
                    }
                    lastSend = now
                }
                if (lastVideo == 0L) {
                    if (now - startedAt > 6000) {
                        fail(
                            "NO_VIDEO",
                            "الكاميرا لا ترسل الصورة. تأكد أنها مشغّلة، وعلى ويندوز اسمح لبرنامج السيرفر في جدار الحماية (الشبكات العامة أيضاً)، ثم اضغط «فحص الاتصال».",
                            "No picture from the camera. Make sure it is on and, on Windows, allow the server program through the firewall (public networks too), then press Check connection.",
                        )
                    }
                } else if (!idleButAlive && quiet > LOST_AFTER_MILLIS && status.value.state == STATE_LIVE) {
                    connecting()
                }
                val p = DatagramPacket(buf, buf.size)
                try {
                    s.receive(p)
                } catch (_: SocketTimeoutException) {
                    continue
                } catch (e: SocketException) {
                    if (!running) break
                    socket?.close()
                    socket = null
                    sleepWhileRunning(1000)
                    continue
                }
                val video = Anesok.parseVideo(buf, p.length) ?: continue
                lastVideo = System.currentTimeMillis()
                assembler.add(video)?.let { publish(it) }
            }
        } finally {
            socket?.close()
            socket = null
            heartbeat?.close()
            heartbeat = null
        }
    }

    private fun onHeartbeat(d: ByteArray, n: Int) {
        if (Anesok.isHeartbeat(d, n)) lastHeartbeat = System.currentTimeMillis()
        val battery = Anesok.battery(d, n)
        val counter = Anesok.photoCounter(d, n) ?: return
        val presses = Anesok.pressesBetween(lastPhotoCounter, counter)
        lastPhotoCounter = counter
        val s = statusFlow.value
        if (presses > 0 || (battery != null && battery != s.battery)) {
            statusFlow.value = s.copy(photoPresses = s.photoPresses + presses, battery = battery ?: s.battery)
        }
    }

    override fun onStop() {
        socket?.close()
        socket = null
    }
}

/** Opens an HTTP connection to a camera on the clinic network (never through a proxy). */
internal fun openCameraConnection(url: String, camera: ServerCamera, readTimeoutMs: Int = 5000): HttpURLConnection {
    val conn = URL(url).openConnection(Proxy.NO_PROXY) as HttpURLConnection
    conn.connectTimeout = 3000
    conn.readTimeout = readTimeoutMs
    conn.useCaches = false
    conn.instanceFollowRedirects = true
    if (camera.username.isNotEmpty() || camera.password.isNotEmpty()) {
        val token = Base64.getEncoder().encodeToString("${camera.username}:${camera.password}".toByteArray())
        conn.setRequestProperty("Authorization", "Basic $token")
    }
    return conn
}

/** Arabic + English words for a failed HTTP camera connection. */
internal fun describeHttpFailure(e: Throwable, camera: ServerCamera): Triple<String, String, String> = when (e) {
    is UnknownHostException -> Triple("UNKNOWN_HOST", "لم يُعثر على العنوان ${camera.host}", "Address ${camera.host} was not found")
    is ConnectException -> Triple(
        "PORT_CLOSED",
        "المنفذ ${camera.effectivePort} مغلق على ${camera.host}. اضغط «فحص الاتصال» لمعرفة المنافذ المفتوحة.",
        "Port ${camera.effectivePort} is closed on ${camera.host}. Press Check connection to see which ports are open.",
    )
    is NoRouteToHostException -> Triple("NO_ROUTE", "لا طريق إلى ${camera.host} من جهاز السيرفر", "No route to ${camera.host} from the server")
    is SocketTimeoutException -> Triple(
        "TIMEOUT",
        "الكاميرا ${camera.host} لا ترد. تأكد أنها على نفس شبكة السيرفر وأن العنوان صحيح.",
        "Camera ${camera.host} does not answer. Check it is on the server's network and the address is right.",
    )
    else -> Triple("CONNECT_FAILED", "تعذر الاتصال بالكاميرا: ${e.message}", "Could not reach the camera: ${e.message}")
}

internal fun isJpeg(b: ByteArray): Boolean = b.size > 4 && b[0] == 0xFF.toByte() && b[1] == 0xD8.toByte()

/**
 * Splits a motion-JPEG byte stream into JPEG pictures by their start (FFD8) and end (FFD9) markers,
 * whatever multipart headers sit between them. Markers are counted in pairs so a small preview
 * picture inside a frame's header does not cut the frame short.
 */
class JpegStreamSplitter(private val maxFrameBytes: Int = 8 * 1024 * 1024) {
    private val current = ByteArrayOutputStream()
    private var depth = 0
    private var prev = -1

    /** Feeds [n] bytes; calls [onFrame] for every whole picture completed. */
    fun feed(buf: ByteArray, n: Int, onFrame: (ByteArray) -> Unit) {
        for (i in 0 until n) {
            val b = buf[i].toInt() and 0xFF
            if (depth > 0) current.write(b)
            if (prev == 0xFF && b == 0xD8) {
                if (depth == 0) {
                    current.reset()
                    current.write(0xFF)
                    current.write(0xD8)
                }
                depth++
            } else if (prev == 0xFF && b == 0xD9 && depth > 0) {
                depth--
                if (depth == 0) onFrame(current.toByteArray())
            }
            if (current.size() > maxFrameBytes) {
                current.reset()
                depth = 0
            }
            prev = b
        }
    }
}

/** A camera with an HTTP address: a motion-JPEG stream, or a still picture fetched again and again. */
class HttpCameraSource(camera: ServerCamera) : CameraSource(camera) {
    @Volatile private var conn: HttpURLConnection? = null

    override fun run() {
        val url = camera.httpUrl()
        val interval = 1000L / camera.maxFps.coerceIn(1, 30)
        while (running) {
            val started = System.currentTimeMillis()
            try {
                val c = openCameraConnection(url, camera)
                conn = c
                val code = c.responseCode
                if (code == 401 || code == 403) {
                    fail("AUTH", "الكاميرا رفضت الدخول: اسم المستخدم أو كلمة المرور غير صحيحة", "The camera refused the login: wrong user name or password")
                    c.disconnect()
                    sleepWhileRunning(3000)
                    continue
                }
                if (code !in 200..299) {
                    fail("HTTP_$code", "الكاميرا ردّت بالرمز $code. تأكد من المسار ($url)", "The camera answered $code. Check the path ($url)")
                    c.disconnect()
                    sleepWhileRunning(3000)
                    continue
                }
                val type = c.contentType.orEmpty().lowercase()
                val stream = c.inputStream
                if (camera.kind == KIND_SNAPSHOT || type.startsWith("image/")) {
                    val bytes = stream.use { it.readBytes() }
                    c.disconnect()
                    if (isJpeg(bytes)) {
                        publish(bytes)
                    } else {
                        fail("NOT_JPEG", "العنوان لا يعطي صورة JPEG (النوع: ${type.ifEmpty { "غير معروف" }})", "The address does not return a JPEG picture (type: ${type.ifEmpty { "unknown" }})")
                        sleepWhileRunning(3000)
                        continue
                    }
                    sleepWhileRunning((interval - (System.currentTimeMillis() - started)).coerceAtLeast(10))
                } else {
                    readMjpeg(stream)
                    c.disconnect()
                    if (running && status.value.state != STATE_ERROR) {
                        connecting("STREAM_ENDED", "انقطع البث، تتم إعادة الاتصال…", "The stream ended, reconnecting…")
                        sleepWhileRunning(1000)
                    } else {
                        sleepWhileRunning(3000)
                    }
                }
            } catch (e: Exception) {
                if (!running) break
                val (code, ar, en) = describeHttpFailure(e, camera)
                fail(code, ar, en)
                sleepWhileRunning(2000)
            } finally {
                conn = null
            }
        }
    }

    private fun readMjpeg(stream: InputStream) {
        val splitter = JpegStreamSplitter()
        val buf = ByteArray(64 * 1024)
        var got = false
        stream.use {
            while (running) {
                val n = it.read(buf)
                if (n < 0) break
                splitter.feed(buf, n) { frame ->
                    got = true
                    publish(frame)
                }
            }
        }
        if (!got && running) {
            fail("NOT_MJPEG", "العنوان لا يعطي بث MJPEG. جرّب نوع «صورة ثابتة» أو مساراً آخر.", "The address gives no MJPEG stream. Try the still picture type or another path.")
        }
    }

    override fun onStop() {
        conn?.disconnect()
    }
}
