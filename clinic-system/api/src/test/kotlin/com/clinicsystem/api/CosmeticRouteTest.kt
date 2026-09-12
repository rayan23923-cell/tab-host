package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CosmeticCatalogServiceRequest
import com.clinicsystem.api.dto.CosmeticCatalogServiceResponse
import com.clinicsystem.api.dto.CosmeticPackageRequest
import com.clinicsystem.api.dto.CosmeticPackageResponse
import com.clinicsystem.api.dto.CosmeticSessionRequest
import com.clinicsystem.api.dto.CosmeticSessionResponse
import com.clinicsystem.api.dto.CosmeticSettingsRequest
import com.clinicsystem.api.dto.CosmeticSettingsResponse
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
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class CosmeticRouteTest {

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
    fun `admin can create, list and update a laser cosmetic session with polymorphic details`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val details = Json.parseToJsonElement("""{"machineName":"Soprano Titanium","wavelength":810,"fluence":22}""")
        val createResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-sessions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticSessionRequest.serializer(),
                    CosmeticSessionRequest(
                        patientId = "p1", patientName = "Jane Doe", date = "2026-01-01",
                        priceIQD = 100000.0, priceUSD = 70.0, doctorId = "doc1",
                        notes = "first laser session", type = "laser", details = details,
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val created = json.decodeFromString(CosmeticSessionResponse.serializer(), createResponse.bodyAsText())
        assertEquals("laser", created.type)
        assertEquals("Soprano Titanium", created.details.jsonObject["machineName"]?.jsonPrimitive?.content)

        client.get("/api/v1/clinics/$clinicId/cosmetic-sessions") { header(HttpHeaders.Authorization, auth) }.assertOk()

        val updateResponse = client.put("/api/v1/clinics/$clinicId/cosmetic-sessions/${created.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticSessionRequest.serializer(),
                    CosmeticSessionRequest(
                        patientId = "p1", patientName = "Jane Doe", date = "2026-01-01",
                        priceIQD = 100000.0, priceUSD = 70.0, paidIQD = 100000.0, paidUSD = 70.0, doctorId = "doc1",
                        notes = "fully paid", type = "laser", details = details,
                    ),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(CosmeticSessionResponse.serializer(), updateResponse.bodyAsText())
        assertEquals(100000.0, updated.paidIQD)
        assertEquals("fully paid", updated.notes)
    }

    @Test
    fun `admin can create and update a cosmetic package`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-packages") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticPackageRequest.serializer(),
                    CosmeticPackageRequest(
                        patientId = "p1", name = "6 Laser Sessions", type = "laser",
                        totalSessions = 6, totalPriceIQD = 600000.0, totalPriceUSD = 420.0, purchaseDate = "2026-01-01",
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val created = json.decodeFromString(CosmeticPackageResponse.serializer(), createResponse.bodyAsText())
        assertEquals(0, created.usedSessions)

        val updateResponse = client.put("/api/v1/clinics/$clinicId/cosmetic-packages/${created.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticPackageRequest.serializer(),
                    CosmeticPackageRequest(
                        patientId = "p1", name = "6 Laser Sessions", type = "laser",
                        totalSessions = 6, usedSessions = 1, totalPriceIQD = 600000.0, totalPriceUSD = 420.0, purchaseDate = "2026-01-01",
                    ),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(CosmeticPackageResponse.serializer(), updateResponse.bodyAsText())
        assertEquals(1, updated.usedSessions)

        client.get("/api/v1/clinics/$clinicId/cosmetic-packages") { header(HttpHeaders.Authorization, auth) }.assertOk()
    }

    @Test
    fun `admin has full CRUD over cosmetic catalog services`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-catalog") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticCatalogServiceRequest.serializer(),
                    CosmeticCatalogServiceRequest(name = "Full Face Laser", type = "laser", price = 150000.0, cost = 40000.0, doctorPercentage = 0.3),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val created = json.decodeFromString(CosmeticCatalogServiceResponse.serializer(), createResponse.bodyAsText())

        client.get("/api/v1/clinics/$clinicId/cosmetic-catalog") { header(HttpHeaders.Authorization, auth) }.assertOk()

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/cosmetic-catalog/${created.id}") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `cosmetic settings are one row per clinic and start absent`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val initial = client.get("/api/v1/clinics/$clinicId/cosmetic-settings") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, initial.status)

        val details = Json.parseToJsonElement("""{"laserBrands":["Soprano","Candela"]}""")
        val putResponse = client.put("/api/v1/clinics/$clinicId/cosmetic-settings") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CosmeticSettingsRequest.serializer(), CosmeticSettingsRequest(exchangeRate = 1480.0, details = details)))
        }
        putResponse.assertOk()
        val saved = json.decodeFromString(CosmeticSettingsResponse.serializer(), putResponse.bodyAsText())
        assertEquals(1480.0, saved.exchangeRate)
        assertEquals(clinicId, saved.clinicId)

        val getAfterPut = client.get("/api/v1/clinics/$clinicId/cosmetic-settings") { header(HttpHeaders.Authorization, auth) }
        getAfterPut.assertOk()
        val fetched = json.decodeFromString(CosmeticSettingsResponse.serializer(), getAfterPut.bodyAsText())
        assertEquals(1480.0, fetched.exchangeRate)
    }

    @Test
    fun `a user without cosmetic permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception6","email":"reception6@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception6@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/cosmetic-sessions") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
