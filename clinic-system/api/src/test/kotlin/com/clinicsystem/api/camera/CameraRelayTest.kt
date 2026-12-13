package com.clinicsystem.api.camera

import java.net.Inet4Address
import java.net.InetAddress
import java.net.ServerSocket
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CameraRelayTest {

    private fun waitFor(timeoutMs: Long = 5000, condition: () -> Boolean): Boolean {
        val until = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < until) {
            if (condition()) return true
            Thread.sleep(20)
        }
        return condition()
    }

    @Test
    fun `start video command matches the bytes the real camera accepts`() {
        val packet = Anesok.startVideo(counter = 1, videoPort = 0x1234, ipv4 = byteArrayOf(192.toByte(), 168.toByte(), 1, 10))
        val expected = intArrayOf(0xee, 0xff, 0xee, 0xff, 0x01, 0x00, 0x04, 0x00, 0x01, 0x00, 0x08, 0x00, 0x34, 0x12, 0x00, 0x00, 0xc0, 0xa8, 0x01, 0x0a)
        assertContentEquals(expected.map { it.toByte() }.toByteArray(), packet)
    }

    @Test
    fun `assembler joins whole frames and drops a frame with a lost packet`() {
        val jpeg = fakeJpeg(3, size = 5000)
        val a = AnesokFrameAssembler()
        val packets = anesokDatagrams(jpeg, frameNumber = 7, firstCounter = 250)
        var out: ByteArray? = null
        for (p in packets) out = a.add(Anesok.parseVideo(p)!!) ?: out
        assertContentEquals(jpeg, out)

        val lossy = anesokDatagrams(jpeg, frameNumber = 8, firstCounter = 0).filterIndexed { i, _ -> i != 1 }
        var lost: ByteArray? = null
        for (p in lossy) lost = a.add(Anesok.parseVideo(p)!!) ?: lost
        assertNull(lost)
        assertEquals(1, a.dropped)
    }

    @Test
    fun `heartbeat gives photo presses and battery`() {
        val hb = ByteArray(29)
        byteArrayOf(0xEE.toByte(), 0xFF.toByte(), 0xEE.toByte(), 0xFF.toByte()).copyInto(hb)
        hb[10] = 0x11; hb[12] = 2; hb[13] = 0xC9.toByte(); hb[14] = 0x01; hb[17] = 0x03
        assertEquals(3, Anesok.photoCounter(hb))
        assertEquals(100, Anesok.battery(hb))
        assertEquals(2, Anesok.pressesBetween(1, 3))
        assertEquals(1, Anesok.pressesBetween(15, 0))
        assertEquals(0, Anesok.pressesBetween(null, 3))
    }

    @Test
    fun `mjpeg splitter finds each picture, also with a preview picture inside`() {
        val frames = mutableListOf<ByteArray>()
        val s = JpegStreamSplitter()
        val a = fakeJpeg(1, 100)
        // A frame whose header carries a small preview JPEG (SOI..EOI nested inside).
        val nested = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 1, 2) + fakeJpeg(2, 20) + byteArrayOf(3, 0xFF.toByte(), 0xD9.toByte())
        val stream = "--b\r\nContent-Type: image/jpeg\r\n\r\n".toByteArray() + a + "\r\n--b\r\n\r\n".toByteArray() + nested + "\r\n".toByteArray()
        // Feed in awkward pieces so markers straddle the reads.
        stream.toList().chunked(7).forEach { c -> val b = c.toByteArray(); s.feed(b, b.size) { frames += it } }
        assertEquals(2, frames.size)
        assertContentEquals(a, frames[0])
        assertContentEquals(nested, frames[1])
    }

    @Test
    fun `anesok source streams from a fake camera`() {
        FakeAnesokCamera().use { cam ->
            val camera = ServerCamera(id = "c1", name = "Cam", kind = KIND_ANESOK, address = "127.0.0.1", port = cam.video.localPort)
            val source = AnesokSource(camera) { InetAddress.getLoopbackAddress() as Inet4Address }
            source.start()
            try {
                assertTrue(waitFor { source.frame.value != null }, "no frame arrived")
                assertTrue(isJpeg(source.frame.value!!.jpeg))
                assertEquals(STATE_LIVE, source.status.value.state)
                assertTrue(cam.startCommands >= 1)
            } finally {
                source.stop()
            }
        }
    }

    @Test
    fun `anesok source stays live when a still camera pauses its pictures`() {
        FakeAnesokCamera().use { cam ->
            val camera = ServerCamera(id = "c3", name = "Cam", kind = KIND_ANESOK, address = "127.0.0.1", port = cam.video.localPort)
            val source = AnesokSource(camera) { InetAddress.getLoopbackAddress() as Inet4Address }
            source.start()
            try {
                assertTrue(waitFor { source.frame.value != null }, "no frame arrived")
                cam.paused = true
                Thread.sleep(4500)
                assertEquals(STATE_LIVE, source.status.value.state)
                assertTrue(source.frame.value != null)
            } finally {
                source.stop()
            }
        }
    }

    @Test
    fun `anesok source explains when the server is not on the camera network`() {
        val camera = ServerCamera(id = "c2", name = "Cam", kind = KIND_ANESOK, address = "192.0.2.1")
        val source = AnesokSource(camera) { null }
        source.start()
        try {
            assertTrue(waitFor { source.status.value.code == "NO_CAMERA_NETWORK" })
            assertEquals(STATE_ERROR, source.status.value.state)
        } finally {
            source.stop()
        }
    }

    @Test
    fun `http source reads mjpeg and snapshot cameras`() {
        FakeHttpCamera().use { cam ->
            val mjpeg = HttpCameraSource(ServerCamera(id = "m", name = "M", kind = KIND_MJPEG, address = "127.0.0.1", port = cam.port, path = "/video"))
            val snap = HttpCameraSource(ServerCamera(id = "s", name = "S", kind = KIND_SNAPSHOT, address = "127.0.0.1", port = cam.port, path = "snap.jpg"))
            mjpeg.start(); snap.start()
            try {
                assertTrue(waitFor { (mjpeg.frame.value?.seq ?: 0) >= 3 }, "mjpeg frames")
                assertTrue(waitFor { (snap.frame.value?.seq ?: 0) >= 2 }, "snapshot frames")
                assertContentEquals(fakeJpeg(1), snap.frame.value!!.jpeg)
            } finally {
                mjpeg.stop(); snap.stop()
            }
        }
    }

    @Test
    fun `http source reports a wrong login and a closed port`() {
        FakeHttpCamera().use { cam ->
            val secret = HttpCameraSource(ServerCamera(id = "a", name = "A", kind = KIND_MJPEG, address = "127.0.0.1", port = cam.port, path = "/secret"))
            secret.start()
            try {
                assertTrue(waitFor { secret.status.value.code == "AUTH" })
            } finally {
                secret.stop()
            }
        }
        val closedPort = ServerSocket(0).use { it.localPort }
        val closed = HttpCameraSource(ServerCamera(id = "b", name = "B", kind = KIND_MJPEG, address = "127.0.0.1", port = closedPort))
        closed.start()
        try {
            assertTrue(waitFor { closed.status.value.code == "PORT_CLOSED" })
        } finally {
            closed.stop()
        }
    }

    @Test
    fun `check of an http camera walks address, port, address and picture`() {
        FakeHttpCamera().use { cam ->
            val ok = CameraDiagnostics().check(ServerCamera(name = "M", kind = KIND_MJPEG, address = "127.0.0.1", port = cam.port, path = "/video"))
            assertTrue(ok.ok, ok.steps.toString())
            assertEquals(listOf("address", "port", "http", "image"), ok.steps.map { it.key })
        }
        val closedPort = ServerSocket(0).use { it.localPort }
        val bad = CameraDiagnostics().check(ServerCamera(name = "X", kind = KIND_MJPEG, address = "127.0.0.1", port = closedPort))
        assertFalse(bad.ok)
        assertEquals(false, bad.steps.first { it.key == "port" }.ok)
    }

    @Test
    fun `service saves cameras in order, keeps the password and shares one reader`() {
        val dir = Files.createTempDirectory("cameras-test").toFile()
        var created = 0
        val service = CameraService(dir, idleStopMillis = 50) { c -> created++; HttpCameraSource(c) }
        val a = service.save(ServerCamera(name = "Room 1", kind = KIND_MJPEG, address = "10.0.0.5", username = "u", password = "p"))
        val b = service.save(ServerCamera(name = "Room 2", kind = KIND_SNAPSHOT, address = "10.0.0.6"))
        assertEquals(listOf("Room 1", "Room 2"), service.responses().map { it.name })
        service.reorder(listOf(b.id, a.id))
        assertEquals(listOf("Room 2", "Room 1"), service.responses().map { it.name })
        assertEquals(listOf(1, 2), service.responses().map { it.order })

        // Editing without retyping the password keeps it; it is never in the response.
        service.save(a.copy(name = "Room 1b", password = ""))
        assertEquals("p", service.camera(a.id)!!.password)
        assertTrue(service.responses().first { it.id == a.id }.hasPassword)

        // Reload from disk.
        val again = CameraService(dir)
        assertEquals(listOf("Room 2", "Room 1b"), again.responses().map { it.name })

        val cam = service.camera(b.id)!!
        val s1 = service.acquire(cam)
        val s2 = service.acquire(cam)
        assertTrue(s1 === s2)
        assertEquals(1, created)
        service.release(b.id, s1)
        service.release(b.id, s2)
        assertTrue(waitFor(2000) { service.running(b.id) == null })
        service.delete(a.id)
        assertEquals(listOf("Room 2"), service.responses().map { it.name })
        assertNotNull(service.camera(b.id))
        service.shutdown()
        dir.deleteRecursively()
    }
}
