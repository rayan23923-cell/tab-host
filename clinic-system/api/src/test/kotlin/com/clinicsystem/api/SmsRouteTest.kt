package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.SendSmsRequest
import com.clinicsystem.api.dto.SendSmsResponse
import com.clinicsystem.api.dto.SmsStatusResponse
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.core.sms.SmsSendResult
import com.clinicsystem.core.sms.SmsSender
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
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
import kotlinx.serialization.json.Json

/** Always reports unavailable — same behavior as [com.clinicsystem.core.sms.NoOpSmsSender], but a
 * distinct fake so a test can assert it was actually consulted rather than just happening to
 * match the default. */
private class FakeSmsSender(private val available: Boolean, private val result: SmsSendResult) : SmsSender {
    var lastPhoneNumber: String? = null
    var lastMessage: String? = null

    override fun isAvailable(): Boolean = available

    override fun send(phoneNumber: String, message: String): SmsSendResult {
        lastPhoneNumber = phoneNumber
        lastMessage = message
        return result
    }
}

class SmsRouteTest {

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

    private suspend fun io.ktor.client.HttpClient.loginAsAdmin(): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    @Test
    fun `sms status is unavailable with the default no-op sender`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/sms/status") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }

        assertEquals(HttpStatusCode.OK, response.status)
        val status = json.decodeFromString(SmsStatusResponse.serializer(), response.bodyAsText())
        assertFalse(status.available)
    }

    @Test
    fun `sms status is available when the host provides a working sender`() = testApplication {
        installTestApp(dbFile, smsSender = FakeSmsSender(available = true, result = SmsSendResult.Sent))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/sms/status") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }

        val status = json.decodeFromString(SmsStatusResponse.serializer(), response.bodyAsText())
        assertTrue(status.available)
    }

    @Test
    fun `send returns unavailable with the default no-op sender`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/sms/send") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendSmsRequest.serializer(), SendSmsRequest("+15551234567", "Reminder: your appointment is tomorrow")))
        }

        assertEquals(HttpStatusCode.OK, response.status)
        val body = json.decodeFromString(SendSmsResponse.serializer(), response.bodyAsText())
        assertEquals("unavailable", body.status)
    }

    @Test
    fun `send passes the phone number and message through to the sender and reports sent`() = testApplication {
        val fakeSender = FakeSmsSender(available = true, result = SmsSendResult.Sent)
        installTestApp(dbFile, smsSender = fakeSender)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/sms/send") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendSmsRequest.serializer(), SendSmsRequest("+15551234567", "Reminder: your appointment is tomorrow")))
        }

        val body = json.decodeFromString(SendSmsResponse.serializer(), response.bodyAsText())
        assertEquals("sent", body.status)
        assertEquals("+15551234567", fakeSender.lastPhoneNumber)
        assertEquals("Reminder: your appointment is tomorrow", fakeSender.lastMessage)
    }

    @Test
    fun `send surfaces a failure reason from the sender`() = testApplication {
        installTestApp(dbFile, smsSender = FakeSmsSender(available = true, result = SmsSendResult.Failed("radio busy")))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/sms/send") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendSmsRequest.serializer(), SendSmsRequest("+15551234567", "hello")))
        }

        val body = json.decodeFromString(SendSmsResponse.serializer(), response.bodyAsText())
        assertEquals("failed", body.status)
        assertEquals("radio busy", body.reason)
    }

    @Test
    fun `send rejects a blank phone number`() = testApplication {
        installTestApp(dbFile, smsSender = FakeSmsSender(available = true, result = SmsSendResult.Sent))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/sms/send") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SendSmsRequest.serializer(), SendSmsRequest("  ", "hello")))
        }

        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `a user without the patients permission gets 403`() = testApplication {
        installTestApp(dbFile, smsSender = FakeSmsSender(available = true, result = SmsSendResult.Sent))
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception3","email":"reception3@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["queue"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception3@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/sms/status") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }

        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
