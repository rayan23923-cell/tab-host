package com.clinicsystem.api.camera

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Ports cameras usually answer on: web pages / MJPEG (80, 8080, 81, 8000, 8081, 88) and RTSP (554). */
val COMMON_CAMERA_PORTS = listOf(80, 8080, 81, 8000, 8081, 88, 554)

private fun step(key: String, ok: Boolean?, titleAr: String, titleEn: String, detailAr: String, detailEn: String) =
    CameraCheckStep(key, ok, titleAr, titleEn, detailAr, detailEn)

/**
 * Step-by-step connection check of one camera from the server machine: its network, the ports, and
 * whether a picture really arrives. Each step says in plain words what is wrong and what to do.
 */
class CameraDiagnostics(private val service: CameraService? = null) {

    fun check(camera: ServerCamera): CameraCheckResult =
        if (camera.kind == KIND_ANESOK) checkAnesok(camera) else checkHttp(camera)

    // ── ANESOK ───────────────────────────────────────────────────────────────

    private fun checkAnesok(camera: ServerCamera): CameraCheckResult {
        val steps = mutableListOf<CameraCheckStep>()
        val ip = runCatching { InetAddress.getByName(camera.host) }.getOrNull()
        if (ip == null) {
            steps += step("address", false, "العنوان", "Address", "عنوان الكاميرا غير صحيح: ${camera.host}", "The camera address is not valid: ${camera.host}")
            return CameraCheckResult(false, steps)
        }
        val mine = serverIpv4Addresses().joinToString("، ") { it.hostAddress }.ifEmpty { "لا شيء" }
        val local = localAddressOnSameNetwork(ip)
        if (local == null) {
            steps += step(
                "network", false, "شبكة الكاميرا", "Camera network",
                "جهاز السيرفر ليس على شبكة الكاميرا (${ip.hostAddress}). وصّل السيرفر بواي فاي الكاميرا ${Anesok.SSID_PREFIX}-… (على ويندوز يمكن استعمال قطعة واي فاي USB ثانية وتبقى العيادة على الكابل). عناوين السيرفر الآن: $mine",
                "The server is not on the camera's network (${ip.hostAddress}). Join the camera's Wi-Fi ${Anesok.SSID_PREFIX}-… (on Windows a second USB Wi-Fi adapter works while the clinic stays on the cable). Server addresses now: ${mine.replace("، ", ", ").replace("لا شيء", "none")}",
            )
            return CameraCheckResult(false, steps)
        }
        steps += step("network", true, "شبكة الكاميرا", "Camera network", "السيرفر على شبكة الكاميرا بالعنوان ${local.hostAddress}", "The server is on the camera's network as ${local.hostAddress}")

        // Device info on UDP 10005: proves the thing at this address is an ANESOK camera.
        val info = askDeviceInfo(ip)
        if (info == null) {
            steps += step(
                "device", false, "رد الكاميرا (UDP ${Anesok.GENERAL_PORT})", "Camera reply (UDP ${Anesok.GENERAL_PORT})",
                "لا رد من ${ip.hostAddress} على المنفذ ${Anesok.GENERAL_PORT}. تأكد أن الكاميرا مشغّلة وأن السيرفر متصل بواي فاي الكاميرا نفسها، لا براوتر عنوانه مشابه.",
                "No answer from ${ip.hostAddress} on port ${Anesok.GENERAL_PORT}. Make sure the camera is on and the server is on the camera's own Wi-Fi, not a router with a similar address.",
            )
            return CameraCheckResult(false, steps)
        }
        val what = listOfNotNull(info.model, info.ssid, info.firmware).joinToString(" · ").ifEmpty { "ANESOK" }
        steps += step("device", true, "رد الكاميرا (UDP ${Anesok.GENERAL_PORT})", "Camera reply (UDP ${Anesok.GENERAL_PORT})", "الكاميرا ردت: $what", "The camera answered: $what")

        // Video on UDP 10006 -> a port of ours. If it is already streaming to viewers, don't take it over.
        val running = service?.running(camera.id)
        val recent = running?.frame?.value?.let { System.currentTimeMillis() - it.atMillis < 2000 } == true
        val probe = if (recent) VideoProbe(VideoProbe.VIDEO, 0) else receivesVideo(ip, local, camera.effectivePort)
        val videoOk = probe.result == VideoProbe.VIDEO
        val others = serverIpv4Addresses().filter { it != local }.joinToString("، ") { it.hostAddress }
        val othersAr = if (others.isEmpty()) "" else " عناوين السيرفر الأخرى: $others."
        val othersEn = if (others.isEmpty()) "" else " Other server addresses: ${others.replace("، ", ", ")}."
        val target = "${local.hostAddress}:${probe.port}"
        steps += when (probe.result) {
            VideoProbe.VIDEO -> step("video", true, "وصول الصورة (UDP ${camera.effectivePort})", "Picture arriving (UDP ${camera.effectivePort})", "الصورة تصل إلى السيرفر", "Pictures reach the server")
            VideoProbe.ACCEPTED -> step(
                "video", false, "وصول الصورة (UDP ${camera.effectivePort})", "Picture arriving (UDP ${camera.effectivePort})",
                "الكاميرا قبلت طلب إرسال الصورة إلى $target لكن الصورة لم تصل. إن كانت نقطة الاتصال (هوتسبوت) أو مشاركة الإنترنت تعمل على جهاز السيرفر فأطفئها مؤقتاً وأعد الفحص من جهاز السيرفر نفسه، لمعرفة إن كانت هي السبب. على ويندوز: اسمح لبرنامج السيرفر في جدار الحماية للشبكات العامة أيضاً.$othersAr",
                "The camera accepted the request to send the picture to $target but no picture arrived. If a hotspot or internet sharing is on on the server device, turn it off for a moment and check again from the server device itself, to see whether it is the cause. On Windows allow the server program through the firewall for public networks too.$othersEn",
            )
            else -> step(
                "video", false, "وصول الصورة (UDP ${camera.effectivePort})", "Picture arriving (UDP ${camera.effectivePort})",
                "الكاميرا لم ترد على طلب الصورة على المنفذ ${camera.effectivePort}. أغلق تطبيق الكاميرا الأصلي إن كان مفتوحاً على أي جهاز، ثم أطفئ الكاميرا وشغّلها وأعد الفحص.$othersAr",
                "The camera did not answer the picture request on port ${camera.effectivePort}. Close the camera's own app on any device, then turn the camera off and on and check again.$othersEn",
            )
        }

        val buttons = AnesokHeartbeat.probe()
        steps += if (buttons) {
            step("buttons", true, "زر الكاميرا (UDP ${Anesok.HEARTBEAT_PORT})", "Camera button (UDP ${Anesok.HEARTBEAT_PORT})", "زر التصوير على الكاميرا يعمل", "The camera's photo button works")
        } else {
            step(
                "buttons", null, "زر الكاميرا (UDP ${Anesok.HEARTBEAT_PORT})", "Camera button (UDP ${Anesok.HEARTBEAT_PORT})",
                "المنفذ ${Anesok.HEARTBEAT_PORT} مشغول ببرنامج آخر على السيرفر، فزر التصوير على الكاميرا لن يلتقط. البث يعمل بدونه.",
                "Port ${Anesok.HEARTBEAT_PORT} is used by another program on the server, so the camera's photo button won't capture. Live view works without it.",
            )
        }
        return CameraCheckResult(videoOk, steps)
    }

    private fun askDeviceInfo(ip: InetAddress): Anesok.DeviceInfo? = runCatching {
        DatagramSocket(0).use { s ->
            s.soTimeout = 1500
            val buf = ByteArray(1024)
            repeat(2) { attempt ->
                val req = Anesok.deviceInfoRequest(attempt + 1)
                s.send(DatagramPacket(req, req.size, ip, Anesok.GENERAL_PORT))
                val until = System.currentTimeMillis() + 1500
                while (System.currentTimeMillis() < until) {
                    val p = DatagramPacket(buf, buf.size)
                    try {
                        s.receive(p)
                    } catch (_: SocketTimeoutException) {
                        break
                    }
                    if (Anesok.replyCommand(buf, p.length) == Anesok.CMD_DEVICE_INFO) return@runCatching Anesok.parseDeviceInfo(buf, p.length)
                }
            }
            null
        }
    }.getOrNull()

    /** What asking the camera for its picture gave: [VIDEO], [ACCEPTED] (it answered, no picture came) or [SILENT]. */
    private class VideoProbe(val result: Int, val port: Int) {
        companion object {
            const val VIDEO = 0
            const val ACCEPTED = 1
            const val SILENT = 2
        }
    }

    /**
     * Asks the camera to stream to a port of ours and listens for 4 s. The request is repeated only while
     * the camera hasn't answered it: each request restarts the stream, so asking again every second could
     * keep a slow-starting stream from ever arriving.
     */
    private fun receivesVideo(ip: InetAddress, local: Inet4Address, port: Int): VideoProbe = runCatching {
        DatagramSocket(0).use { s ->
            s.soTimeout = 250
            val buf = ByteArray(2048)
            val until = System.currentTimeMillis() + 4000
            var counter = 1
            var accepted = false
            var lastAsk = 0L
            while (System.currentTimeMillis() < until) {
                val now = System.currentTimeMillis()
                if (!accepted && now - lastAsk >= 1000) {
                    val req = Anesok.startVideo(counter++, s.localPort, local.address)
                    s.send(DatagramPacket(req, req.size, ip, port))
                    lastAsk = now
                }
                val p = DatagramPacket(buf, buf.size)
                try {
                    s.receive(p)
                } catch (_: SocketTimeoutException) {
                    continue
                }
                if (Anesok.parseVideo(buf, p.length) != null) return@runCatching VideoProbe(VideoProbe.VIDEO, s.localPort)
                if (Anesok.replyCommand(buf, p.length) == Anesok.CMD_START_VIDEO) accepted = true
            }
            VideoProbe(if (accepted) VideoProbe.ACCEPTED else VideoProbe.SILENT, s.localPort)
        }
    }.getOrDefault(VideoProbe(VideoProbe.SILENT, 0))

    // ── HTTP cameras ─────────────────────────────────────────────────────────

    private fun checkHttp(camera: ServerCamera): CameraCheckResult {
        val steps = mutableListOf<CameraCheckStep>()
        val host = camera.host
        val ip = runCatching { InetAddress.getByName(host) }.getOrNull()
        if (ip == null) {
            steps += step("address", false, "العنوان", "Address", "لم يُعثر على العنوان $host", "Address $host was not found")
            return CameraCheckResult(false, steps)
        }
        val local = localAddressOnSameNetwork(ip)
        steps += step(
            "address", true, "العنوان", "Address",
            if (local != null) "${ip.hostAddress} على نفس شبكة السيرفر" else "${ip.hostAddress} (ليس على نفس الشبكة الفرعية للسيرفر؛ يعمل فقط إن كان الراوتر يوصل بينهما)",
            if (local != null) "${ip.hostAddress} is on the server's network" else "${ip.hostAddress} (not on the server's subnet; works only if the router connects them)",
        )

        val port = camera.effectivePort
        val portOpen = tcpOpen(ip, port, 2000)
        var openPorts = emptyList<Int>()
        if (!portOpen) {
            openPorts = scanPorts(ip, COMMON_CAMERA_PORTS.filter { it != port })
            val listAr = if (openPorts.isEmpty()) "ولا يوجد منفذ كاميرا معروف مفتوح عليها (${COMMON_CAMERA_PORTS.joinToString(", ")}). تأكد أن الكاميرا مشغّلة وعنوانها صحيح." else "المنافذ المفتوحة عليها: ${openPorts.joinToString(", ")}"
            val listEn = if (openPorts.isEmpty()) "and no usual camera port is open (${COMMON_CAMERA_PORTS.joinToString(", ")}). Check the camera is on and the address is right." else "Open ports on it: ${openPorts.joinToString(", ")}"
            steps += step("port", false, "المنفذ $port", "Port $port", "المنفذ $port مغلق على ${ip.hostAddress}، $listAr", "Port $port is closed on ${ip.hostAddress}, $listEn")
            if (openPorts == listOf(554)) steps += rtspNote()
            return CameraCheckResult(false, steps, openPorts)
        }
        steps += step("port", true, "المنفذ $port", "Port $port", "المنفذ $port مفتوح", "Port $port is open")

        val url = camera.httpUrl()
        try {
            val c = openCameraConnection(url, camera, readTimeoutMs = 4000)
            val code = c.responseCode
            val type = c.contentType.orEmpty()
            when {
                code == 401 || code == 403 -> {
                    steps += step("http", false, "الدخول للكاميرا", "Camera login", "الكاميرا تطلب اسم مستخدم وكلمة مرور صحيحين (الرمز $code)", "The camera needs a correct user name and password (code $code)")
                    c.disconnect()
                    return CameraCheckResult(false, steps, openPorts)
                }
                code !in 200..299 -> {
                    steps += step("http", false, "رابط البث", "Stream address", "الرابط $url ردّ بالرمز $code. تأكد من المسار من دليل الكاميرا.", "$url answered $code. Check the path in the camera's manual.")
                    c.disconnect()
                    return CameraCheckResult(false, steps, openPorts)
                }
            }
            steps += step("http", true, "رابط البث", "Stream address", "الرابط يعمل ($type)", "The address works ($type)")
            val picture = firstPicture(c, camera)
            c.disconnect()
            steps += if (picture != null) {
                step("image", true, "وصول الصورة", "Picture arriving", "وصلت صورة (${picture.size / 1024} ك.ب)", "A picture arrived (${picture.size / 1024} KB)")
            } else {
                step(
                    "image", false, "وصول الصورة", "Picture arriving",
                    "الرابط لا يعطي صورة JPEG. إن كانت الكاميرا تدعم RTSP فقط فاختر من إعداداتها رابط MJPEG أو صورة ثابتة (snapshot).",
                    "The address gives no JPEG picture. If the camera only offers RTSP, pick its MJPEG or snapshot address in its settings.",
                )
            }
            return CameraCheckResult(picture != null, steps, openPorts)
        } catch (e: Exception) {
            val (_, ar, en) = describeHttpFailure(e, camera)
            steps += step("http", false, "رابط البث", "Stream address", ar, en)
            return CameraCheckResult(false, steps, openPorts)
        }
    }

    private fun rtspNote() = step(
        "rtsp", null, "RTSP", "RTSP",
        "المنفذ 554 (RTSP) مفتوح. المتصفح لا يشغّل RTSP، فاختر من إعدادات الكاميرا رابط MJPEG أو صورة ثابتة على منفذ الويب.",
        "Port 554 (RTSP) is open. Browsers can't play RTSP, so pick the camera's MJPEG or snapshot address on its web port.",
    )

    private fun firstPicture(c: java.net.HttpURLConnection, camera: ServerCamera): ByteArray? {
        val type = c.contentType.orEmpty().lowercase()
        c.inputStream.use { input ->
            if (camera.kind == KIND_SNAPSHOT || type.startsWith("image/")) {
                val bytes = input.readNBytes(16 * 1024 * 1024)
                return bytes.takeIf { isJpeg(it) }
            }
            val splitter = JpegStreamSplitter()
            val buf = ByteArray(32 * 1024)
            val until = System.currentTimeMillis() + 4000
            var found: ByteArray? = null
            while (found == null && System.currentTimeMillis() < until) {
                val n = input.read(buf)
                if (n < 0) break
                splitter.feed(buf, n) { if (found == null) found = it }
            }
            return found
        }
    }

    /**
     * Looks for cameras the server can reach: an ANESOK camera on its default address when the server
     * is on that network, and devices on the server's own networks with a camera port open.
     */
    fun discover(): List<DiscoveredCamera> {
        val found = mutableListOf<DiscoveredCamera>()
        val anesokIp = InetAddress.getByName(Anesok.DEFAULT_IP)
        if (localAddressOnSameNetwork(anesokIp) != null) {
            askDeviceInfo(anesokIp)?.let { info ->
                val what = listOfNotNull(info.model, info.ssid).joinToString(" · ").ifEmpty { "ANESOK" }
                found += DiscoveredCamera(KIND_ANESOK, Anesok.DEFAULT_IP, Anesok.VIDEO_PORT, "كاميرا أسنان: $what", "Dental camera: $what")
            }
        }
        val pool = Executors.newFixedThreadPool(64)
        try {
            val mine = serverIpv4Addresses().take(2)
            val tasks = mine.flatMap { me ->
                val b = me.address
                (1..254).filter { it != (b[3].toInt() and 0xFF) }.map { last ->
                    Callable {
                        val host = InetAddress.getByAddress(byteArrayOf(b[0], b[1], b[2], last.toByte()))
                        if (host.hostAddress == Anesok.DEFAULT_IP && found.any { it.kind == KIND_ANESOK }) return@Callable null
                        val open = COMMON_CAMERA_PORTS.filter { tcpOpen(host, it, 250) }
                        if (open.isEmpty()) null else host.hostAddress to open
                    }
                }
            }
            val results = pool.invokeAll(tasks, 40, TimeUnit.SECONDS)
            for (f in results) {
                val r = runCatching { f.get() }.getOrNull() ?: continue
                val (host, open) = r
                val web = open.firstOrNull { it != 554 }
                found += DiscoveredCamera(
                    KIND_MJPEG, host, web ?: 554,
                    "منافذ مفتوحة: ${open.joinToString(", ")}" + if (web == null) " (RTSP فقط)" else "",
                    "Open ports: ${open.joinToString(", ")}" + if (web == null) " (RTSP only)" else "",
                )
                if (found.size >= 40) break
            }
        } finally {
            pool.shutdownNow()
        }
        return found
    }

    companion object {
        fun tcpOpen(ip: InetAddress, port: Int, timeoutMs: Int): Boolean = try {
            Socket().use { it.connect(InetSocketAddress(ip, port), timeoutMs) }
            true
        } catch (_: Exception) {
            false
        }

        fun scanPorts(ip: InetAddress, ports: List<Int>): List<Int> {
            if (ports.isEmpty()) return emptyList()
            val pool = Executors.newFixedThreadPool(ports.size)
            return try {
                pool.invokeAll(ports.map { p -> Callable { if (tcpOpen(ip, p, 800)) p else null } })
                    .mapNotNull { runCatching { it.get() }.getOrNull() }
                    .sorted()
            } finally {
                pool.shutdownNow()
            }
        }
    }
}
