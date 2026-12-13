package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.camera.CamerasResponse
import com.clinicsystem.api.camera.FakeHttpCamera
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import io.ktor.websocket.Frame
import io.ktor.websocket.readText
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json

class CameraRouteTest {
    private lateinit var dbFile: File
    private val json = Json { ignoreUnknownKeys = true }

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
        File(dbFile.absoluteFile.parentFile, "cameras.json").delete()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
        File(dbFile.absoluteFile.parentFile, "cameras.json").delete()
    }

    private suspend fun HttpClient.loginAsAdmin(): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    @Test
    fun `cameras need a sign-in`() = testApplication {
        installTestApp(dbFile)
        assertEquals(HttpStatusCode.Unauthorized, client.get("/api/v1/cameras").status)
    }

    @Test
    fun `a check before saving needs no name, and a missing address is a failed step`() = testApplication {
        installTestApp(dbFile)
        FakeHttpCamera().use { cam ->
            val auth = "Bearer ${client.loginAsAdmin().accessToken}"
            val noName = client.post("/api/v1/cameras/check") {
                header(HttpHeaders.Authorization, auth)
                contentType(ContentType.Application.Json)
                setBody("""{"name":"","kind":"mjpeg","address":"127.0.0.1","port":${cam.port},"path":"/video"}""")
            }
            assertEquals(HttpStatusCode.OK, noName.status, noName.bodyAsText())
            assertTrue(noName.bodyAsText().contains("\"ok\":true"), noName.bodyAsText())

            val noAddress = client.post("/api/v1/cameras/check") {
                header(HttpHeaders.Authorization, auth)
                contentType(ContentType.Application.Json)
                setBody("""{"name":"","kind":"anesok","address":"  "}""")
            }
            assertEquals(HttpStatusCode.OK, noAddress.status, noAddress.bodyAsText())
            assertTrue(noAddress.bodyAsText().contains("\"ok\":false"), noAddress.bodyAsText())
            assertTrue(noAddress.bodyAsText().contains("\"key\":\"address\""), noAddress.bodyAsText())
        }
    }

    @Test
    fun `admin adds orders and deletes cameras, and a browser watches one live`() = testApplication {
        installTestApp(dbFile)
        FakeHttpCamera().use { cam ->
            val token = client.loginAsAdmin()
            val auth = "Bearer ${token.accessToken}"

            suspend fun add(name: String, path: String): CamerasResponse {
                val r = client.post("/api/v1/cameras") {
                    header(HttpHeaders.Authorization, auth)
                    contentType(ContentType.Application.Json)
                    setBody("""{"name":"$name","kind":"mjpeg","address":"127.0.0.1","port":${cam.port},"path":"$path","password":"secret"}""")
                }
                assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
                return json.decodeFromString(CamerasResponse.serializer(), r.bodyAsText())
            }
            add("Chair 1", "/video")
            val list = add("Chair 2", "/video")
            assertEquals(listOf("Chair 1", "Chair 2"), list.cameras.map { it.name })
            assertTrue(list.cameras.all { it.hasPassword })
            assertTrue(!client.get("/api/v1/cameras") { header(HttpHeaders.Authorization, auth) }.bodyAsText().contains("secret"))

            val reordered = client.put("/api/v1/cameras/order") {
                header(HttpHeaders.Authorization, auth)
                contentType(ContentType.Application.Json)
                setBody("""{"ids":["${list.cameras[1].id}","${list.cameras[0].id}"]}""")
            }
            assertEquals(listOf("Chair 2", "Chair 1"), json.decodeFromString(CamerasResponse.serializer(), reordered.bodyAsText()).cameras.map { it.name })

            val check = client.post("/api/v1/cameras/${list.cameras[0].id}/check") { header(HttpHeaders.Authorization, auth) }
            assertEquals(HttpStatusCode.OK, check.status)
            assertTrue(check.bodyAsText().contains("\"ok\":true"), check.bodyAsText())

            val ws = createClient { install(WebSockets) }
            ws.webSocket("/api/v1/cameras/${list.cameras[0].id}/live?token=${token.accessToken}") {
                var gotPicture = false
                var gotStatus = false
                withTimeout(10_000) {
                    while (!(gotPicture && gotStatus)) {
                        when (val f = incoming.receive()) {
                            is Frame.Binary -> gotPicture = f.data.size > 4 && f.data[0] == 0xFF.toByte() && f.data[1] == 0xD8.toByte()
                            is Frame.Text -> if (f.readText().contains("\"type\":\"status\"")) gotStatus = true
                            else -> Unit
                        }
                    }
                }
            }

            // A viewer that acks gets no more than ACK_WINDOW pictures until it acks one.
            ws.webSocket("/api/v1/cameras/${list.cameras[0].id}/live?token=${token.accessToken}&ack=1") {
                var pictures = 0
                withTimeoutOrNull(1500) {
                    while (true) if (incoming.receive() is Frame.Binary) pictures++
                }
                assertEquals(com.clinicsystem.api.routes.ACK_WINDOW, pictures)
                send(Frame.Text("ack"))
                withTimeout(5_000) { while (incoming.receive() !is Frame.Binary) Unit }
            }

            val deleted = client.delete("/api/v1/cameras/${list.cameras[0].id}") { header(HttpHeaders.Authorization, auth) }
            assertEquals(listOf("Chair 2"), json.decodeFromString(CamerasResponse.serializer(), deleted.bodyAsText()).cameras.map { it.name })
        }
    }

    @Test
    fun `a viewer limited to 15 fps gets every other picture of a 30 fps camera, even when its timing wobbles`() {
        val gap = com.clinicsystem.api.routes.minFrameGapMillis(15)
        // A 30 fps camera: about 33 ms apart, give or take a few.
        val arrivals = listOf(0L, 35, 64, 101, 131, 168, 198, 232, 266, 301, 330, 367, 397)
        var lastSent = -10_000L
        val sent = arrivals.filter { t -> (t - lastSent >= gap).also { if (it) lastSent = t } }
        assertEquals(listOf(0L, 64, 131, 198, 266, 330, 397), sent)
        assertTrue(minFrameGapMillisIsBelowOnePeriod())
    }

    private fun minFrameGapMillisIsBelowOnePeriod(): Boolean =
        (1..30).all { fps -> com.clinicsystem.api.routes.minFrameGapMillis(fps) < 1000L / fps }
}
