package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreateQueueEntryRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.QueueEntryResponse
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
import io.ktor.client.statement.HttpResponse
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class QueueRouteTest {

    private lateinit var dbFile: File
    private val json = Json { ignoreUnknownKeys = true }

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    private suspend fun HttpClient.loginAsAdmin(): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    private fun HttpResponse.assertOk() = assertEquals(HttpStatusCode.OK, status)

    @Test
    fun `admin can create list mark-called and delete a queue entry`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/queue") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateQueueEntryRequest.serializer(),
                    CreateQueueEntryRequest(patientName = "Jane", serviceType = "checkup", timestamp = "2026-01-01T00:00:00Z", sequenceNumber = 1),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val entry = json.decodeFromString(QueueEntryResponse.serializer(), createResponse.bodyAsText())
        assertEquals(false, entry.isCalled)

        val listResponse = client.get("/api/v1/clinics/$clinicId/queue") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()
        val list = json.decodeFromString(serializer<List<QueueEntryResponse>>(), listResponse.bodyAsText())
        assertTrue(list.any { it.id == entry.id })

        val calledResponse = client.put("/api/v1/clinics/$clinicId/queue/${entry.id}/called") {
            header(HttpHeaders.Authorization, auth)
        }
        calledResponse.assertOk()
        val called = json.decodeFromString(QueueEntryResponse.serializer(), calledResponse.bodyAsText())
        assertEquals(true, called.isCalled)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/queue/${entry.id}") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `a user without queue permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception2","email":"reception2@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception2@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/queue") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }

    @Test
    fun `creating a queue entry pushes a queue_updated event to a connected client`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId
        val wsClient = createClient { install(WebSockets) }

        wsClient.webSocket(
            "/api/v1/clinics/$clinicId/realtime",
            request = { header(HttpHeaders.Authorization, "Bearer ${token.accessToken}") },
        ) {
            withTimeout(2_000) {
                while (com.clinicsystem.api.realtime.RealtimeHub.countConnected(clinicId) == 0) {
                    kotlinx.coroutines.delay(10)
                }
            }

            client.post("/api/v1/clinics/$clinicId/queue") {
                header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
                contentType(ContentType.Application.Json)
                setBody(
                    json.encodeToString(
                        CreateQueueEntryRequest.serializer(),
                        CreateQueueEntryRequest(patientName = "Test Patient", serviceType = "general", timestamp = "now", sequenceNumber = 1),
                    ),
                )
            }

            val frame = withTimeout(5_000) { incoming.receive() }
            val text = (frame as Frame.Text).readText()
            assertTrue(text.contains("queue_updated"))
        }
    }
}
