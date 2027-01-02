package com.clinicsystem.api

import com.clinicsystem.api.control.ApplyResult
import com.clinicsystem.api.control.HostSetting
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.control.ServerHostControl
import com.clinicsystem.api.push.NtfyPush
import com.clinicsystem.api.push.NtfySettings
import com.clinicsystem.api.realtime.notifyNewRequest
import com.clinicsystem.api.realtime.sendNotification
import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class NtfyPushTest {
    private class Received(val path: String, val auth: String?, val body: JsonObject)

    private val received = LinkedBlockingQueue<Received>()
    private var status = 200
    private lateinit var server: HttpServer
    private var settings: NtfySettings? = null

    @BeforeTest
    fun setUp() {
        server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/") { ex ->
            val body = ex.requestBody.readBytes().toString(Charsets.UTF_8)
            received.add(Received(ex.requestURI.path, ex.requestHeaders.getFirst("Authorization"), Json.parseToJsonElement(body).jsonObject))
            ex.sendResponseHeaders(status, -1)
            ex.close()
        }
        server.start()
        settings = NtfySettings(enabled = true, server = "http://127.0.0.1:${server.address.port}", topic = "azo-test")
        ServerControlCenter.host = object : ServerHostControl {
            override val platformLabel = "اختبار"
            override fun settings() = emptyList<HostSetting>()
            override fun apply(changes: Map<String, String>) = ApplyResult("", false)
            override fun restart() {}
            override fun passwordHash(): String? = null
            override fun savePasswordHash(hash: String) {}
            override fun ntfy() = settings
        }
    }

    @AfterTest
    fun tearDown() {
        ServerControlCenter.host = null
        server.stop(0)
    }

    private fun next() = assertNotNull(received.poll(10, TimeUnit.SECONDS), "nothing reached ntfy")
    private fun Received.text(key: String) = body.getValue(key).jsonPrimitive.content

    @Test
    fun `a new request goes to the topic without the patient's name`() = runBlocking {
        notifyNewRequest("c1", "lab_request", "طلب تحليل جديد", "مريم علي", "u1")
        val r = next()
        assertEquals("/", r.path)
        assertEquals("azo-test", r.text("topic"))
        assertEquals("طلب تحليل جديد", r.text("title"))
        assertNull(r.auth)
        assertFalse("مريم" in r.body.toString())
    }

    @Test
    fun `names are sent only when turned on, with the token`() = runBlocking {
        settings = settings!!.copy(includeDetails = true, token = "tk_abc")
        notifyNewRequest("c1", "lab_request", "طلب تحليل جديد", "مريم علي", "u1")
        val r = next()
        assertEquals("مريم علي", r.text("message"))
        assertEquals("Bearer tk_abc", r.auth)
    }

    @Test
    fun `a staff-written notice does not leak its own title`() = runBlocking {
        sendNotification("c1", title = "راجعوا مريم علي", body = "غرفة 3", kind = "lab_request")
        assertFalse("مريم" in next().body.toString())
    }

    @Test
    fun `nothing is sent while it is off`() = runBlocking {
        settings = settings!!.copy(enabled = false)
        notifyNewRequest("c1", "lab_request", "طلب تحليل جديد", "مريم علي", "u1")
        assertNull(received.poll(500, TimeUnit.MILLISECONDS))
    }

    @Test
    fun `the test message reports why it failed`() {
        NtfyPush.sendTest(settings!!)
        next()
        status = 403
        assertTrue("رمز الدخول" in assertFailsWith<IllegalStateException> { NtfyPush.sendTest(settings!!) }.message!!)
        assertFailsWith<IllegalArgumentException> { NtfyPush.sendTest(settings!!.copy(topic = "a b")) }
        assertFailsWith<IllegalArgumentException> { NtfyPush.sendTest(settings!!.copy(server = "ftp://x")) }
    }

    @Test
    fun `page changes are checked, and an empty topic asks for a new one`() {
        val s = settings!!
        assertEquals(s.copy(enabled = false, token = "tk_1"), s.withChanges(mapOf("NTFY_ENABLED" to "false", "NTFY_TOKEN" to "tk_1", "port" to "1")))
        assertEquals("", s.withChanges(mapOf("NTFY_TOPIC" to "")).topic)
        assertFailsWith<IllegalArgumentException> { s.withChanges(mapOf("NTFY_TOPIC" to "قناة")) }
        assertTrue(NtfySettings.isValidTopic(NtfySettings.newTopic()))
        assertFalse(NtfySettings.newTopic() == NtfySettings.newTopic())
    }
}
