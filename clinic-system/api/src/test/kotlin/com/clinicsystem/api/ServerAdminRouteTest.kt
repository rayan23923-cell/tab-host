package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.control.ApplyResult
import com.clinicsystem.api.control.HostSetting
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.control.ServerHostControl
import com.clinicsystem.api.control.ServerPassword
import io.ktor.client.plugins.cookies.HttpCookies
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ServerAdminRouteTest {

    private class FakeHost : ServerHostControl {
        var hash: String? = null
        val values = mutableMapOf("port" to "8080", "auto" to "true", "token" to "abc")
        var applied: Map<String, String>? = null
        var restarts = 0
        override val platformLabel = "اختبار"
        override fun settings() = listOf(
            HostSetting("port", "المنفذ", "int", values["port"]!!, "الشبكة", min = 1024, max = 65535),
            HostSetting("auto", "تشغيل تلقائي", "bool", values["auto"]!!, "التشغيل"),
            HostSetting("token", "رمز", "secret", values["token"]!!, "التشغيل"),
        )
        override fun apply(changes: Map<String, String>): ApplyResult {
            applied = changes
            values.putAll(changes)
            return ApplyResult("تم", restarting = "port" in changes)
        }
        override fun restart() { restarts++ }
        override fun passwordHash() = hash
        override fun savePasswordHash(hash: String) { this.hash = hash }
    }

    private lateinit var dbFile: File
    private lateinit var host: FakeHost

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
        host = FakeHost()
        ServerControlCenter.host = host
    }

    @AfterTest
    fun tearDown() {
        ServerControlCenter.host = null
        dbFile.delete()
    }

    @Test
    fun `password hashes verify only the right password`() {
        val h = ServerPassword.hash("secret123")
        assertTrue(ServerPassword.verify("secret123", h))
        assertFalse(ServerPassword.verify("secret124", h))
        assertFalse(ServerPassword.verify("secret123", null))
        assertFalse(ServerPassword.verify("secret123", "junk"))
    }

    @Test
    fun `first password only from the server itself, then login and settings`() = testApplication {
        installTestApp(dbFile)
        val c = createClient { install(HttpCookies) }

        assertTrue(c.get("/server-admin").bodyAsText().contains("إعدادات السيرفر"))
        assertTrue(c.get("/server-admin/api/state").bodyAsText().contains("\"passwordSet\":false"))

        // From the LAN (through the local TLS proxy / tunnel): refused.
        val remote = c.post("/server-admin/api/setup") {
            header("X-Azo-Admin", "1"); header("X-Forwarded-For", "192.168.1.20")
            contentType(ContentType.Application.Json); setBody("""{"password":"secret123"}""")
        }
        assertEquals(HttpStatusCode.Forbidden, remote.status)
        // Without the CSRF header: refused.
        assertEquals(HttpStatusCode.Forbidden, c.post("/server-admin/api/setup") { contentType(ContentType.Application.Json); setBody("""{"password":"secret123"}""") }.status)
        // Too short.
        assertEquals(HttpStatusCode.BadRequest, c.post("/server-admin/api/setup") { header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json); setBody("""{"password":"123"}""") }.status)

        val setup = c.post("/server-admin/api/setup") { header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json); setBody("""{"password":"secret123"}""") }
        assertEquals(HttpStatusCode.OK, setup.status)
        assertTrue(ServerPassword.verify("secret123", host.hash))

        val settings = c.get("/server-admin/api/settings").bodyAsText()
        assertTrue(settings.contains("\"key\":\"port\""))
        assertFalse(settings.contains("abc"), "a secret value must never be sent to the browser")

        val save = c.post("/server-admin/api/settings") {
            header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json)
            setBody("""{"values":{"port":"9090","auto":"true","token":"","unknown":"x"}}""")
        }
        assertEquals(HttpStatusCode.OK, save.status)
        assertEquals(mapOf("port" to "9090"), host.applied)
        assertTrue(save.bodyAsText().contains("\"restarting\":true"))

        val bad = c.post("/server-admin/api/settings") {
            header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json); setBody("""{"values":{"port":"80"}}""")
        }
        assertEquals(HttpStatusCode.BadRequest, bad.status)

        assertEquals(HttpStatusCode.OK, c.post("/server-admin/api/restart") { header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json); setBody("{}") }.status)
        assertEquals(1, host.restarts)
    }

    @Test
    fun `login needs the password and locks out after five wrong tries`() = testApplication {
        installTestApp(dbFile)
        host.hash = ServerPassword.hash("secret123")
        val c = createClient { install(HttpCookies) }

        assertEquals(HttpStatusCode.Unauthorized, c.get("/server-admin/api/settings").status)
        assertEquals(HttpStatusCode.Conflict, c.post("/server-admin/api/setup") { header("X-Azo-Admin", "1"); contentType(ContentType.Application.Json); setBody("""{"password":"other123"}""") }.status)

        repeat(5) {
            val r = c.post("/server-admin/api/login") {
                header("X-Azo-Admin", "1"); header("X-Forwarded-For", "192.168.1.30")
                contentType(ContentType.Application.Json); setBody("""{"password":"wrong"}""")
            }
            assertEquals(HttpStatusCode.Unauthorized, r.status)
        }
        val locked = c.post("/server-admin/api/login") {
            header("X-Azo-Admin", "1"); header("X-Forwarded-For", "192.168.1.30")
            contentType(ContentType.Application.Json); setBody("""{"password":"secret123"}""")
        }
        assertEquals(HttpStatusCode.TooManyRequests, locked.status)

        val ok = c.post("/server-admin/api/login") {
            header("X-Azo-Admin", "1"); header("X-Forwarded-For", "192.168.1.31")
            contentType(ContentType.Application.Json); setBody("""{"password":"secret123"}""")
        }
        assertEquals(HttpStatusCode.OK, ok.status)
        assertEquals(HttpStatusCode.OK, c.get("/server-admin/api/settings").status)
    }

    @Test
    fun `page says unavailable without a host program`() = testApplication {
        ServerControlCenter.host = null
        installTestApp(dbFile)
        assertTrue(client.get("/server-admin/api/state").bodyAsText().contains("\"available\":false"))
    }
}
