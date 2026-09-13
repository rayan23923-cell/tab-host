package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PharmacyDrugRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.forms.MultiPartFormDataContent
import io.ktor.client.request.forms.formData
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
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
import kotlin.test.assertNull
import kotlinx.serialization.json.Json

class PharmacyDrugImageRouteTest {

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
    fun `admin can upload, download, and delete a pharmacy drug image`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val drugResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-drugs") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyDrugRequest.serializer(), PharmacyDrugRequest(name = "Paracetamol", quantity = 100, sellingPrice = 2.0)))
        }
        val drug = json.decodeFromString(PharmacyDrugResponse.serializer(), drugResponse.bodyAsText())
        assertNull(drug.imagePath)

        val imageBytes = byteArrayOf(0x11, 0x22, 0x33, 0x44)
        val uploadResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}/image") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            imageBytes,
                            Headers.build {
                                append(HttpHeaders.ContentType, "image/png")
                                append(HttpHeaders.ContentDisposition, "filename=\"box.png\"")
                            },
                        )
                    },
                ),
            )
        }
        uploadResponse.assertOk()
        val updated = json.decodeFromString(PharmacyDrugResponse.serializer(), uploadResponse.bodyAsText())
        val imageUrl = updated.imagePath!!
        assertEquals("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}/image", imageUrl)

        val downloadResponse = client.get(imageUrl) { header(HttpHeaders.Authorization, auth) }
        downloadResponse.assertOk()
        assertEquals(imageBytes.toList(), downloadResponse.bodyAsBytes().toList())

        val deleteResponse = client.delete(imageUrl) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val afterDelete = client.get(imageUrl) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NotFound, afterDelete.status)
    }

    @Test
    fun `a general PUT to the drug does not clear an uploaded image`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val drugResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-drugs") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyDrugRequest.serializer(), PharmacyDrugRequest(name = "Paracetamol", quantity = 100, sellingPrice = 2.0)))
        }
        val drug = json.decodeFromString(PharmacyDrugResponse.serializer(), drugResponse.bodyAsText())

        val firstUpload = client.put("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}/image") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            byteArrayOf(1),
                            Headers.build {
                                append(HttpHeaders.ContentType, "image/png")
                                append(HttpHeaders.ContentDisposition, "filename=\"box.png\"")
                            },
                        )
                    },
                ),
            )
        }
        firstUpload.assertOk()

        val editResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyDrugRequest.serializer(), PharmacyDrugRequest(name = "Paracetamol 500mg", quantity = 90, sellingPrice = 2.5)))
        }
        editResponse.assertOk()
        val edited = json.decodeFromString(PharmacyDrugResponse.serializer(), editResponse.bodyAsText())
        assertEquals("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}/image", edited.imagePath)
        assertEquals(90, edited.quantity)
    }

    @Test
    fun `a user without pharmacy permission gets 403 uploading a drug image`() = testApplication {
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
        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception1@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/pharmacy-drugs/some-id/image") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
