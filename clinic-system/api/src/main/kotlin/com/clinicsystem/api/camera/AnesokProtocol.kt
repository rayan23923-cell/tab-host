package com.clinicsystem.api.camera

import java.io.ByteArrayOutputStream

/**
 * The ANESOK-401 WiFi dental camera's UDP protocol, the same one the clinic app speaks directly
 * (clinic-app/lib/services/anesok_camera/wire.dart, documented in anesok-cam/docs/PROTOCOL.md).
 * The server speaks it too so that a browser, which cannot open UDP sockets, can watch the camera
 * through the server.
 *
 * Only commands whose meaning was confirmed on the real camera are built here: check-online (0x01)
 * and start-video (0x04). Never add guessed opcodes: the vendor library also has format/reset/firmware.
 */
object Anesok {
    const val DEFAULT_IP = "192.168.1.1"

    /** Camera UDP 10005: general commands (check-online). */
    const val GENERAL_PORT = 10005

    /** Camera UDP 10006: start-video; also the source port of the video datagrams. */
    const val VIDEO_PORT = 10006

    /** The camera pushes its heartbeat (buttons, battery) to this UDP port of whoever streams. */
    const val HEARTBEAT_PORT = 10007

    const val SSID_PREFIX = "ANESOK-401"

    private val MAGIC = byteArrayOf(0xEE.toByte(), 0xFF.toByte(), 0xEE.toByte(), 0xFF.toByte())
    private const val HEADER = 12
    const val CMD_DEVICE_INFO = 0x01
    const val CMD_START_VIDEO = 0x04

    fun command(cmd: Int, counter: Int, payload: ByteArray = ByteArray(0)): ByteArray {
        val b = ByteArray(HEADER + payload.size)
        MAGIC.copyInto(b, 0)
        b[4] = (counter and 0xFF).toByte()
        b[5] = ((counter shr 8) and 0xFF).toByte()
        b[6] = (cmd and 0xFF).toByte()
        b[7] = ((cmd shr 8) and 0xFF).toByte()
        b[8] = 0x01
        b[10] = (payload.size and 0xFF).toByte()
        b[11] = ((payload.size shr 8) and 0xFF).toByte()
        payload.copyInto(b, HEADER)
        return b
    }

    /** Makes the camera stream to [videoPort] on [ipv4] (4 bytes, network order). Sent to [VIDEO_PORT]. */
    fun startVideo(counter: Int, videoPort: Int, ipv4: ByteArray): ByteArray {
        require(ipv4.size == 4)
        return command(
            CMD_START_VIDEO,
            counter,
            byteArrayOf(
                (videoPort and 0xFF).toByte(), ((videoPort shr 8) and 0xFF).toByte(),
                0, 0,
                ipv4[0], ipv4[1], ipv4[2], ipv4[3],
            ),
        )
    }

    fun deviceInfoRequest(counter: Int): ByteArray = command(CMD_DEVICE_INFO, counter)

    fun hasMagic(d: ByteArray, length: Int = d.size): Boolean =
        length >= 4 && d[0] == MAGIC[0] && d[1] == MAGIC[1] && d[2] == MAGIC[2] && d[3] == MAGIC[3]

    /** Command id of a reply, or null when [d] is not a command reply. */
    fun replyCommand(d: ByteArray, length: Int = d.size): Int? {
        if (length < HEADER || !hasMagic(d, length)) return null
        return (d[6].toInt() and 0xFF) or ((d[7].toInt() and 0xFF) shl 8)
    }

    data class DeviceInfo(val model: String?, val ssid: String?, val firmware: String?)

    /** Best-effort read of the 140-byte reply to 0x01 (text fields found by pattern). */
    fun parseDeviceInfo(d: ByteArray, length: Int = d.size): DeviceInfo {
        val text = buildString { for (i in 0 until length) { val c = d[i].toInt() and 0xFF; append(if (c in 0x20..0x7E) c.toChar() else ' ') } }
        return DeviceInfo(
            model = Regex("[A-Z]{2}\\d{3}-[A-Z]+-\\d+").find(text)?.value,
            ssid = Regex("ANESOK-[A-Za-z0-9-]+").find(text)?.value,
            firmware = Regex("V\\d+(?=\\D)").find(text)?.value,
        )
    }

    /** One video datagram: [0]=1, [1]=packet counter, [2]=frame number, [3]=1 on the last packet, [4..5]=packets in frame. */
    class VideoPacket(val packetCounter: Int, val frameNumber: Int, val isLast: Boolean, val packetsInFrame: Int, val payload: ByteArray)

    private const val VIDEO_HEADER = 16

    fun parseVideo(d: ByteArray, length: Int = d.size): VideoPacket? {
        if (length <= VIDEO_HEADER || d[0].toInt() != 0x01) return null
        return VideoPacket(
            packetCounter = d[1].toInt() and 0xFF,
            frameNumber = d[2].toInt() and 0xFF,
            isLast = d[3].toInt() == 1,
            packetsInFrame = (d[4].toInt() and 0xFF) or ((d[5].toInt() and 0xFF) shl 8),
            payload = d.copyOfRange(VIDEO_HEADER, length),
        )
    }

    /** True for the 29-byte heartbeat (command byte 10 = 0x11). */
    fun isHeartbeat(d: ByteArray, length: Int = d.size): Boolean = length > 21 && hasMagic(d, length) && (d[10].toInt() and 0xFF) == 0x11

    /** The photo key's 4-bit press counter (byte 17, low nibble), or null if [d] is not a heartbeat. */
    fun photoCounter(d: ByteArray, length: Int = d.size): Int? = if (isHeartbeat(d, length)) d[17].toInt() and 0x0F else null

    /** Battery percentage from a type-2 heartbeat (bits 1-7 of the u16 at [13..14]), else null. */
    fun battery(d: ByteArray, length: Int = d.size): Int? {
        if (!isHeartbeat(d, length) || (d[12].toInt() and 0xFF) != 2) return null
        val raw = (d[13].toInt() and 0xFF) or ((d[14].toInt() and 0xFF) shl 8)
        return ((raw shr 1) and 0x7F).coerceIn(0, 100)
    }

    /** Presses between two 4-bit counter readings; 0 when unknown or when the jump means the camera restarted. */
    fun pressesBetween(previous: Int?, current: Int): Int {
        if (previous == null) return 0
        val delta = (current - previous) and 0xF
        return if (delta in 1..9) delta else 0
    }
}

/**
 * Joins video datagrams into whole JPEG frames. A frame is kept only when every packet of it came
 * (UDP loses a few percent here); a broken frame is dropped, never shown corrupted.
 */
class AnesokFrameAssembler {
    private val parts = ArrayList<Anesok.VideoPacket>()
    private var frame: Int? = null
    var dropped = 0
        private set
    var delivered = 0
        private set

    fun add(p: Anesok.VideoPacket): ByteArray? {
        if (frame != p.frameNumber) {
            if (parts.isNotEmpty()) dropped++
            parts.clear()
            frame = p.frameNumber
        }
        parts.add(p)
        if (!p.isLast) return null
        val complete = parts.size == p.packetsInFrame && inSequence()
        var out: ByteArray? = null
        if (complete) {
            val b = ByteArrayOutputStream(parts.sumOf { it.payload.size })
            for (part in parts) b.write(part.payload)
            out = b.toByteArray()
            delivered++
        } else {
            dropped++
        }
        parts.clear()
        frame = null
        return out
    }

    private fun inSequence(): Boolean {
        for (i in 1 until parts.size) {
            if (parts[i].packetCounter != ((parts[i - 1].packetCounter + 1) and 0xFF)) return false
        }
        return true
    }
}
