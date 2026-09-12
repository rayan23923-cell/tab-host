package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CostEntryRequest
import com.clinicsystem.api.dto.CostEntryResponse
import com.clinicsystem.api.dto.ExpenseEntryRequest
import com.clinicsystem.api.dto.ExpenseEntryResponse
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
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
import kotlinx.serialization.json.Json

class FinanceRouteTest {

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
    fun `admin can create list update and delete a cost entry`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/costs") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CostEntryRequest.serializer(),
                    CostEntryRequest(patientId = "p1", serviceName = "Filling", totalAmount = 100.0, paidAmount = 40.0, date = "2026-01-01T00:00:00Z"),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val entry = json.decodeFromString(CostEntryResponse.serializer(), createResponse.bodyAsText())
        assertEquals(100.0, entry.totalAmount)

        val listResponse = client.get("/api/v1/clinics/$clinicId/costs") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()

        val updateResponse = client.put("/api/v1/clinics/$clinicId/costs/${entry.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CostEntryRequest.serializer(),
                    CostEntryRequest(patientId = "p1", serviceName = "Filling", totalAmount = 100.0, paidAmount = 100.0, date = "2026-01-01T00:00:00Z"),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(CostEntryResponse.serializer(), updateResponse.bodyAsText())
        assertEquals(100.0, updated.paidAmount)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/costs/${entry.id}") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `admin can create and fetch an expense with attachment paths round-tripped`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/expenses") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    ExpenseEntryRequest.serializer(),
                    ExpenseEntryRequest(
                        description = "Gloves",
                        amount = 25.5,
                        date = "2026-01-01T00:00:00Z",
                        category = "supplies",
                        attachmentPaths = listOf("/local/receipt1.jpg", "/local/receipt2.jpg"),
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val entry = json.decodeFromString(ExpenseEntryResponse.serializer(), createResponse.bodyAsText())
        assertEquals(listOf("/local/receipt1.jpg", "/local/receipt2.jpg"), entry.attachmentPaths)

        val listResponse = client.get("/api/v1/clinics/$clinicId/expenses") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()
    }

    @Test
    fun `a user without cost permission gets 403`() = testApplication {
        installTestApp(dbFile)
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

        val response = client.get("/api/v1/clinics/$clinicId/costs") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
