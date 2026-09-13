package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CosmeticSessionFileResponse
import com.clinicsystem.api.dto.CosmeticSessionRequest
import com.clinicsystem.api.dto.CosmeticSessionResponse
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.forms.MultiPartFormDataContent
import io.ktor.client.request.forms.formData
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsBytes
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.Headers
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class CosmeticSessionFileRouteTest {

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
    fun `admin can upload, list, download, and delete a cosmetic session photo`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val details = Json.parseToJsonElement("""{"machineName":"Soprano Titanium"}""")
        val sessionResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-sessions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticSessionRequest.serializer(),
                    CosmeticSessionRequest(
                        patientId = "p1", patientName = "Jane Doe", date = "2026-01-01",
                        priceIQD = 100000.0, priceUSD = 70.0, doctorId = "doc1",
                        notes = null, type = "laser", details = details,
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, sessionResponse.status)
        val session = json.decodeFromString(CosmeticSessionResponse.serializer(), sessionResponse.bodyAsText())

        val imageBytes = byteArrayOf(0x11, 0x22, 0x33, 0x44)
        val uploadResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-sessions/${session.id}/files?kind=before") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            imageBytes,
                            Headers.build {
                                append(HttpHeaders.ContentType, "image/jpeg")
                                append(HttpHeaders.ContentDisposition, "filename=\"before.jpg\"")
                            },
                        )
                    },
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, uploadResponse.status)
        val uploaded = json.decodeFromString(CosmeticSessionFileResponse.serializer(), uploadResponse.bodyAsText())
        assertEquals("before", uploaded.kind)
        assertEquals("before.jpg", uploaded.originalFileName)

        val listResponse = client.get("/api/v1/clinics/$clinicId/cosmetic-sessions/${session.id}/files") {
            header(HttpHeaders.Authorization, auth)
        }
        listResponse.assertOk()
        val files = json.decodeFromString(serializer<List<CosmeticSessionFileResponse>>(), listResponse.bodyAsText())
        assertEquals(1, files.size)

        val downloadResponse = client.get(uploaded.url) { header(HttpHeaders.Authorization, auth) }
        downloadResponse.assertOk()
        assertEquals(imageBytes.toList(), downloadResponse.bodyAsBytes().toList())

        val deleteResponse = client.delete(uploaded.url) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val afterDelete = client.get(uploaded.url) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NotFound, afterDelete.status)
    }

    @Test
    fun `uploading without a kind query parameter is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val details = Json.parseToJsonElement("""{}""")
        val sessionResponse = client.post("/api/v1/clinics/$clinicId/cosmetic-sessions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CosmeticSessionRequest.serializer(),
                    CosmeticSessionRequest(
                        patientId = "p1", patientName = "No Kind", date = "2026-01-01",
                        priceIQD = 0.0, priceUSD = 0.0, doctorId = "doc1",
                        notes = null, type = "botox", details = details,
                    ),
                ),
            )
        }
        val session = json.decodeFromString(CosmeticSessionResponse.serializer(), sessionResponse.bodyAsText())

        val response = client.post("/api/v1/clinics/$clinicId/cosmetic-sessions/${session.id}/files") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append("file", byteArrayOf(1), Headers.build { append(HttpHeaders.ContentType, "image/jpeg") })
                    },
                ),
            )
        }
        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `a user without cosmetic permission gets 403 uploading a session photo`() = testApplication {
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
        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception2@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/cosmetic-sessions/some-id/files") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
