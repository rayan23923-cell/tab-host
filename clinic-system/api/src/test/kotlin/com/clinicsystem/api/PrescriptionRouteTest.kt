package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreatePrescriptionRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PrescriptionResponse
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.dto.UpdatePrescriptionStatusRequest
import io.ktor.client.HttpClient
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
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class PrescriptionRouteTest {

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
    fun `admin can create list get and update the status of a prescription`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/prescriptions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreatePrescriptionRequest.serializer(),
                    CreatePrescriptionRequest(patientName = "Jane Doe", date = "2026-01-01T00:00:00Z"),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val prescription = json.decodeFromString(PrescriptionResponse.serializer(), createResponse.bodyAsText())
        assertEquals("Jane Doe", prescription.patientName)
        assertEquals("pending", prescription.status)

        val getResponse = client.get("/api/v1/clinics/$clinicId/prescriptions/${prescription.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        getResponse.assertOk()

        val listResponse = client.get("/api/v1/clinics/$clinicId/prescriptions") {
            header(HttpHeaders.Authorization, auth)
        }
        listResponse.assertOk()
        val prescriptions = json.decodeFromString(serializer<List<PrescriptionResponse>>(), listResponse.bodyAsText())
        assertTrue(prescriptions.any { it.id == prescription.id })

        val statusResponse = client.put("/api/v1/clinics/$clinicId/prescriptions/${prescription.id}/status") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(UpdatePrescriptionStatusRequest.serializer(), UpdatePrescriptionStatusRequest("dispensed")))
        }
        statusResponse.assertOk()
        val updated = json.decodeFromString(PrescriptionResponse.serializer(), statusResponse.bodyAsText())
        assertEquals("dispensed", updated.status)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/prescriptions/${prescription.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val getAfterDelete = client.get("/api/v1/clinics/$clinicId/prescriptions/${prescription.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        assertEquals(HttpStatusCode.NotFound, getAfterDelete.status)
    }

    @Test
    fun `a user without prescription permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"accountant1","email":"accountant1@clinic.local","password":"pw123456","defaultRole":"ACCOUNTANT","permissions":["cost"]}""",
            )
        }
        val accountantLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("accountant1@clinic.local", "pw123456")))
        }
        val accountantToken = json.decodeFromString(TokenResponse.serializer(), accountantLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/prescriptions") {
            header(HttpHeaders.Authorization, "Bearer ${accountantToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
