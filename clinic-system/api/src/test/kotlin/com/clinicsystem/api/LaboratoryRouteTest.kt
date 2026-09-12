package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreateLabRequestRequest
import com.clinicsystem.api.dto.LabRequestResponse
import com.clinicsystem.api.dto.LabTestRequest
import com.clinicsystem.api.dto.LabTestResponse
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.dto.UpdateLabRequestRequest
import io.ktor.client.HttpClient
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
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

class LaboratoryRouteTest {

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
    fun `admin can create a lab test, request it for a patient, and complete the request`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val testResponse = client.post("/api/v1/clinics/$clinicId/lab-tests") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LabTestRequest.serializer(), LabTestRequest(name = "CBC", department = "Hematology", price = 10.0)))
        }
        assertEquals(HttpStatusCode.Created, testResponse.status)
        val labTest = json.decodeFromString(LabTestResponse.serializer(), testResponse.bodyAsText())

        val requestResponse = client.post("/api/v1/clinics/$clinicId/lab-requests") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateLabRequestRequest.serializer(),
                    CreateLabRequestRequest(
                        patientId = "p1",
                        patientName = "Jane",
                        testIds = listOf(labTest.id),
                        date = "2026-01-01T00:00:00Z",
                        basePrice = 10.0,
                        totalPrice = 10.0,
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, requestResponse.status)
        val labRequest = json.decodeFromString(LabRequestResponse.serializer(), requestResponse.bodyAsText())
        assertEquals("pending", labRequest.status)
        assertEquals(listOf(labTest.id), labRequest.testIds)

        val listResponse = client.get("/api/v1/clinics/$clinicId/lab-requests") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()

        val completeResponse = client.put("/api/v1/clinics/$clinicId/lab-requests/${labRequest.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    UpdateLabRequestRequest.serializer(),
                    UpdateLabRequestRequest(
                        status = "completed",
                        results = buildJsonObject { put(labTest.id, "5.2") },
                        sentToAccountant = true,
                    ),
                ),
            )
        }
        completeResponse.assertOk()
        val completed = json.decodeFromString(LabRequestResponse.serializer(), completeResponse.bodyAsText())
        assertEquals("completed", completed.status)
        assertEquals(true, completed.sentToAccountant)
    }

    @Test
    fun `a user without laboratory permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception3","email":"reception3@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception3@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/lab-tests") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
