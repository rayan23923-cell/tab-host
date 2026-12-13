package com.clinicsystem.api.camera

import com.sun.net.httpserver.HttpServer
import java.io.ByteArrayOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress

/** A tiny JPEG-shaped picture: SOI, some bytes, EOI. Enough for the relay, which never decodes. */
fun fakeJpeg(marker: Int, size: Int = 3000): ByteArray {
    val b = ByteArray(size) { ((it * 7 + marker) % 200).toByte() }
    b[0] = 0xFF.toByte(); b[1] = 0xD8.toByte()
    b[size - 2] = 0xFF.toByte(); b[size - 1] = 0xD9.toByte()
    return b
}

/** Splits [jpeg] into ANESOK video datagrams exactly like the camera does. */
fun anesokDatagrams(jpeg: ByteArray, frameNumber: Int, firstCounter: Int): List<ByteArray> {
    val chunks = jpeg.toList().chunked(1400).map { it.toByteArray() }
    return chunks.mapIndexed { i, chunk ->
        val last = i == chunks.lastIndex
        val header = byteArrayOf(
            0x01, ((firstCounter + i) and 0xFF).toByte(), (frameNumber and 0xFF).toByte(), if (last) 1 else 0,
            (if (last) chunks.size and 0xFF else 0).toByte(), 0, 0x08, 0, 0, 0, 0xE0.toByte(), 0x50, 0x80.toByte(), 0x02, 0xE0.toByte(), 0x01,
        )
        header + chunk
    }
}

/**
 * A fake ANESOK camera on loopback: answers check-online on its general socket and, after a
 * start-video command on its video socket, streams frames to the port named in the command.
 */
class FakeAnesokCamera : AutoCloseable {
    val general = DatagramSocket(0, InetAddress.getLoopbackAddress())
    val video = DatagramSocket(0, InetAddress.getLoopbackAddress())
    @Volatile var startCommands = 0
    @Volatile private var target: Int? = null
    @Volatile private var open = true
    /** True stops the pictures, like a real camera looking at a still scene. */
    @Volatile var paused = false

    init {
        Thread({
            val buf = ByteArray(256)
            while (open) {
                val p = DatagramPacket(buf, buf.size)
                try { video.receive(p) } catch (_: Exception) { break }
                if (Anesok.replyCommand(buf, p.length) == Anesok.CMD_START_VIDEO) {
                    startCommands++
                    target = (buf[12].toInt() and 0xFF) or ((buf[13].toInt() and 0xFF) shl 8)
                    val reply = buf.copyOf(12).also { it[9] = 0x02; it[10] = 0; it[11] = 0 }
                    video.send(DatagramPacket(reply, reply.size, p.address, p.port))
                }
            }
        }, "fake-anesok-cmd").apply { isDaemon = true; start() }
        Thread({
            var frame = 0
            var counter = 0
            while (open) {
                val t = target
                if (t != null && !paused) {
                    val packets = anesokDatagrams(fakeJpeg(frame), frame, counter)
                    counter += packets.size
                    for (d in packets) runCatching { video.send(DatagramPacket(d, d.size, InetAddress.getLoopbackAddress(), t)) }
                    frame++
                }
                Thread.sleep(40)
            }
        }, "fake-anesok-video").apply { isDaemon = true; start() }
    }

    override fun close() {
        open = false
        general.close()
        video.close()
    }
}

/** A fake IP camera: `/video` is a motion-JPEG stream, `/snap.jpg` one picture, `/secret` needs a login. */
class FakeHttpCamera : AutoCloseable {
    private val server = HttpServer.create(InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0)
    val port: Int get() = server.address.port

    init {
        server.createContext("/video") { ex ->
            ex.responseHeaders.add("Content-Type", "multipart/x-mixed-replace; boundary=frame")
            ex.sendResponseHeaders(200, 0)
            try {
                ex.responseBody.use { out ->
                    repeat(200) { i ->
                        val jpeg = fakeJpeg(i)
                        val part = ByteArrayOutputStream()
                        part.write("--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpeg.size}\r\n\r\n".toByteArray())
                        part.write(jpeg)
                        part.write("\r\n".toByteArray())
                        out.write(part.toByteArray())
                        out.flush()
                        Thread.sleep(40)
                    }
                }
            } catch (_: Exception) {
            }
        }
        server.createContext("/snap.jpg") { ex ->
            val jpeg = fakeJpeg(1)
            ex.responseHeaders.add("Content-Type", "image/jpeg")
            ex.sendResponseHeaders(200, jpeg.size.toLong())
            ex.responseBody.use { it.write(jpeg) }
        }
        server.createContext("/secret") { ex ->
            ex.sendResponseHeaders(401, -1)
            ex.close()
        }
        server.executor = java.util.concurrent.Executors.newCachedThreadPool()
        server.start()
    }

    override fun close() = server.stop(0)
}
