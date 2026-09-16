package com.clinicsystem.api

import com.clinicsystem.ai.MAX_EXTRACTION_TEXT_LENGTH
import com.clinicsystem.ai.MAX_QUESTION_LENGTH
import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.AiAskRequest
import com.clinicsystem.api.dto.AiStatusResponse
import com.clinicsystem.api.dto.DentalChartExtractionRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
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

class AiRouteTest {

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

    @Test
    fun `AI status is disabled by default`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/ai/status") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }

        assertEquals(HttpStatusCode.OK, response.status)
        val status = json.decodeFromString(AiStatusResponse.serializer(), response.bodyAsText())
        assertFalse(status.enabled)
    }

    @Test
    fun `AI status is disabled when enabled without a configured key`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("AI_ENABLED" to "true"))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/ai/status") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }

        val status = json.decodeFromString(AiStatusResponse.serializer(), response.bodyAsText())
        assertFalse(status.enabled)
    }

    @Test
    fun `AI status is enabled once the server opts in and a key is configured`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("AI_ENABLED" to "true", "ANTHROPIC_API_KEY" to "sk-ant-test"))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/ai/status") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }

        val status = json.decodeFromString(AiStatusResponse.serializer(), response.bodyAsText())
        assertTrue(status.enabled)
    }

    @Test
    fun `a user without the ai_assistant permission gets 403 even when AI is enabled server-wide`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("AI_ENABLED" to "true", "ANTHROPIC_API_KEY" to "sk-ant-test"))
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception1","email":"reception1@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception1@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/ai/status") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }

        assertEquals(HttpStatusCode.Forbidden, response.status)
    }

    @Test
    fun `dental chart extraction returns 503 when AI is disabled`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/ai/dental-chart/extract") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(DentalChartExtractionRequest.serializer(), DentalChartExtractionRequest("upper right molar has caries")))
        }

        assertEquals(HttpStatusCode.ServiceUnavailable, response.status)
    }

    @Test
    fun `dental chart extraction rejects text over the length limit even when AI is enabled`() = testApplication {
        // A fake key is enough here: the request never actually reaches Claude, since the length
        // check runs before AiService calls the extractor — see AiServiceTest for that ordering.
        installTestApp(dbFile, extraEnv = mapOf("AI_ENABLED" to "true", "ANTHROPIC_API_KEY" to "sk-ant-test"))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/ai/dental-chart/extract") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    DentalChartExtractionRequest.serializer(),
                    DentalChartExtractionRequest("a".repeat(MAX_EXTRACTION_TEXT_LENGTH + 1)),
                ),
            )
        }

        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `ask returns 503 when AI is disabled`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/ai/ask") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(AiAskRequest.serializer(), AiAskRequest("how many patients today?")))
        }

        assertEquals(HttpStatusCode.ServiceUnavailable, response.status)
    }

    @Test
    fun `ask rejects a question over the length limit even when AI is enabled`() = testApplication {
        // A fake key is enough: the length check runs before AiService ever calls the assistant.
        installTestApp(dbFile, extraEnv = mapOf("AI_ENABLED" to "true", "ANTHROPIC_API_KEY" to "sk-ant-test"))
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.post("/api/v1/clinics/$clinicId/ai/ask") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(AiAskRequest.serializer(), AiAskRequest("a".repeat(MAX_QUESTION_LENGTH + 1))))
        }

        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `ask requires the ai_assistant permission`() = testApplication {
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

        val response = client.post("/api/v1/clinics/$clinicId/ai/ask") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(AiAskRequest.serializer(), AiAskRequest("how many patients today?")))
        }

        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
