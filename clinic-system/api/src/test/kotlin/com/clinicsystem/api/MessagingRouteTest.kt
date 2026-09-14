package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.ClinicUserResponse
import com.clinicsystem.api.dto.CreateClinicUserRequest
import com.clinicsystem.api.dto.EditMessageRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.MessageResponse
import com.clinicsystem.api.dto.SendMessageRequest
import com.clinicsystem.api.dto.StaffDirectoryEntryResponse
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
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

class MessagingRouteTest {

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

    private suspend fun HttpClient.login(email: String, password: String): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(email, password)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    private suspend fun HttpClient.createStaff(
        clinicId: String,
        adminToken: String,
        username: String,
        email: String,
        permissions: List<String>,
    ): ClinicUserResponse {
        val response = post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer $adminToken")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicUserRequest.serializer(),
                    CreateClinicUserRequest(username = username, email = email, password = "pw123456", defaultRole = "RECEPTION", permissions = permissions),
                ),
            )
        }
        return json.decodeFromString(ClinicUserResponse.serializer(), response.bodyAsText())
    }

    @Test
    fun `sending a broadcast message succeeds with a null recipient`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val response = client.post("/api/v1/clinics/${admin.user.clinicId}/messages") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendMessageRequest.serializer(), SendMessageRequest(recipientId = null, body = "Staff meeting at 5")))
        }
        assertEquals(HttpStatusCode.Created, response.status)
        val message = json.decodeFromString(MessageResponse.serializer(), response.bodyAsText())
        assertEquals("Staff meeting at 5", message.body)
        assertNull(message.recipientId)
    }

    @Test
    fun `the sender can edit their own message but nobody else can`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId
        client.createStaff(clinicId, admin.accessToken, "doctor1", "doctor1@clinic.local", listOf("messages"))
        val doctorToken = client.login("doctor1@clinic.local", "pw123456")

        val sendResponse = client.post("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendMessageRequest.serializer(), SendMessageRequest(recipientId = null, body = "Original")))
        }
        val message = json.decodeFromString(MessageResponse.serializer(), sendResponse.bodyAsText())

        val forbidden = client.put("/api/v1/clinics/$clinicId/messages/${message.id}") {
            header(HttpHeaders.Authorization, "Bearer ${doctorToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(EditMessageRequest.serializer(), EditMessageRequest(body = "Hijacked")))
        }
        assertEquals(HttpStatusCode.Forbidden, forbidden.status)

        val editResponse = client.put("/api/v1/clinics/$clinicId/messages/${message.id}") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(EditMessageRequest.serializer(), EditMessageRequest(body = "Edited")))
        }
        assertEquals(HttpStatusCode.OK, editResponse.status)
        val edited = json.decodeFromString(MessageResponse.serializer(), editResponse.bodyAsText())
        assertEquals("Edited", edited.body)
    }

    @Test
    fun `the sender can delete their own message but nobody else can`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId
        client.createStaff(clinicId, admin.accessToken, "doctor1", "doctor1@clinic.local", listOf("messages"))
        val doctorToken = client.login("doctor1@clinic.local", "pw123456")

        val sendResponse = client.post("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendMessageRequest.serializer(), SendMessageRequest(recipientId = null, body = "Delete me")))
        }
        val message = json.decodeFromString(MessageResponse.serializer(), sendResponse.bodyAsText())

        val forbidden = client.delete("/api/v1/clinics/$clinicId/messages/${message.id}") {
            header(HttpHeaders.Authorization, "Bearer ${doctorToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, forbidden.status)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/messages/${message.id}") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
        }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val inbox = client.get("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
        }
        assertTrue(!inbox.bodyAsText().contains("Delete me"))
    }

    @Test
    fun `a direct message is visible to sender and recipient but not a third staff member`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId

        client.createStaff(clinicId, admin.accessToken, "doctor1", "doctor1@clinic.local", listOf("messages"))
        val nurse = client.createStaff(clinicId, admin.accessToken, "nurse1", "nurse1@clinic.local", listOf("messages"))

        val doctorToken = client.login("doctor1@clinic.local", "pw123456")
        client.post("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${doctorToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendMessageRequest.serializer(), SendMessageRequest(recipientId = nurse.id, body = "Patient ready")))
        }

        val nurseToken = client.login("nurse1@clinic.local", "pw123456")
        val nurseInbox = client.get("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${nurseToken.accessToken}")
        }
        val nurseMessages = json.decodeFromString(ListSerializer(MessageResponse.serializer()), nurseInbox.bodyAsText())
        assertTrue(nurseMessages.any { it.body == "Patient ready" })

        val adminInbox = client.get("/api/v1/clinics/$clinicId/messages") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
        }
        val adminMessages = json.decodeFromString(ListSerializer(MessageResponse.serializer()), adminInbox.bodyAsText())
        assertTrue(adminMessages.none { it.body == "Patient ready" })
    }

    @Test
    fun `staff directory excludes the caller and lists other active staff`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId
        client.createStaff(clinicId, admin.accessToken, "doctor1", "doctor1@clinic.local", listOf("messages"))

        val response = client.get("/api/v1/clinics/$clinicId/staff-directory") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
        }
        val entries = json.decodeFromString(ListSerializer(StaffDirectoryEntryResponse.serializer()), response.bodyAsText())
        assertTrue(entries.any { it.username == "doctor1" })
        assertTrue(entries.none { it.id == admin.user.id })
    }

    @Test
    fun `a broadcast message arrives over the realtime websocket to a connected client`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId
        client.createStaff(clinicId, admin.accessToken, "doctor1", "doctor1@clinic.local", listOf("messages"))
        val doctorToken = client.login("doctor1@clinic.local", "pw123456")

        val wsClient = createClient { install(WebSockets) }

        wsClient.webSocket(
            "/api/v1/clinics/$clinicId/realtime",
            request = { header(HttpHeaders.Authorization, "Bearer ${doctorToken.accessToken}") },
        ) {
            // The 101 response the client acts on here is sent before RealtimeRoutes' handler
            // body (auth check, then RealtimeHub.register) finishes running server-side — wait
            // for that registration to actually land instead of racing it with the POST below.
            withTimeout(2_000) {
                while (com.clinicsystem.api.realtime.RealtimeHub.countConnected(clinicId) == 0) {
                    kotlinx.coroutines.delay(10)
                }
            }

            client.post("/api/v1/clinics/$clinicId/messages") {
                header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
                contentType(ContentType.Application.Json)
                setBody(json.encodeToString(SendMessageRequest.serializer(), SendMessageRequest(recipientId = null, body = "Hello team")))
            }

            val frame = withTimeout(5_000) { incoming.receive() }
            val text = (frame as Frame.Text).readText()
            assertTrue(text.contains("Hello team"))
        }
    }

    @Test
    fun `an unauthenticated websocket connection is rejected`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId

        val wsClient = createClient { install(WebSockets) }

        wsClient.webSocket("/api/v1/clinics/$clinicId/realtime") {
            val frame = withTimeout(5_000) { incoming.receiveCatching() }
            assertTrue(frame.isClosed)
        }
    }
}
