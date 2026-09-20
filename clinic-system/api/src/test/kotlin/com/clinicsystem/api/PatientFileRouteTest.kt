package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreatePatientRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PatientFileResponse
import com.clinicsystem.api.dto.PatientResponse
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
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class PatientFileRouteTest {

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
    fun `admin can upload, list, download, and delete a patient photo`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val patientResponse = client.post("/api/v1/clinics/$clinicId/patients") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest(name = "Jane Doe", age = "30", sex = "female")))
        }
        assertEquals(HttpStatusCode.Created, patientResponse.status)
        val patient = json.decodeFromString(PatientResponse.serializer(), patientResponse.bodyAsText())

        val imageBytes = byteArrayOf(0x11, 0x22, 0x33, 0x44)
        val uploadResponse = client.post("/api/v1/clinics/$clinicId/patients/${patient.id}/files?kind=photo") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            imageBytes,
                            Headers.build {
                                append(HttpHeaders.ContentType, "image/jpeg")
                                append(HttpHeaders.ContentDisposition, "filename=\"smile.jpg\"")
                            },
                        )
                    },
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, uploadResponse.status)
        val uploaded = json.decodeFromString(PatientFileResponse.serializer(), uploadResponse.bodyAsText())
        assertEquals("photo", uploaded.kind)
        assertEquals("smile.jpg", uploaded.originalFileName)
        assertEquals(imageBytes.size.toLong(), uploaded.sizeBytes)

        val listResponse = client.get("/api/v1/clinics/$clinicId/patients/${patient.id}/files") {
            header(HttpHeaders.Authorization, auth)
        }
        listResponse.assertOk()
        val files = json.decodeFromString(serializer<List<PatientFileResponse>>(), listResponse.bodyAsText())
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
    fun `an STL scan larger than the old 15 MiB limit uploads as model3d, keeps its extension, and downloads intact`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val patient = json.decodeFromString(
            PatientResponse.serializer(),
            client.post("/api/v1/clinics/$clinicId/patients") {
                header(HttpHeaders.Authorization, auth)
                contentType(ContentType.Application.Json)
                setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest(name = "STL Test", age = "40", sex = "male")))
            }.bodyAsText(),
        )

        // 20 MiB: a typical intraoral-scanner file, and above the previous 15 MiB default upload limit.
        val scan = ByteArray(20 * 1024 * 1024) { (it * 31 % 253).toByte() }
        val uploadResponse = client.post("/api/v1/clinics/$clinicId/patients/${patient.id}/files?kind=model3d") {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            scan,
                            Headers.build {
                                append(HttpHeaders.ContentType, "model/stl")
                                append(HttpHeaders.ContentDisposition, "filename=\"upper_jaw.stl\"")
                            },
                        )
                    },
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, uploadResponse.status, uploadResponse.bodyAsText().take(300))
        val uploaded = json.decodeFromString(PatientFileResponse.serializer(), uploadResponse.bodyAsText())
        assertEquals("model3d", uploaded.kind)
        assertEquals("upper_jaw.stl", uploaded.originalFileName)
        assertEquals(scan.size.toLong(), uploaded.sizeBytes)
        // The Flutter client tells file types apart by the URL's extension.
        assertTrue(uploaded.url.endsWith(".stl"), "url should end with .stl but was ${uploaded.url}")

        val download = client.get(uploaded.url) { header(HttpHeaders.Authorization, auth) }
        download.assertOk()
        assertTrue(scan.contentEquals(download.bodyAsBytes()), "downloaded bytes differ from the uploaded scan")

        // It is listed under the patient with the right kind.
        val listed = json.decodeFromString(
            serializer<List<PatientFileResponse>>(),
            client.get("/api/v1/clinics/$clinicId/patients/${patient.id}/files") { header(HttpHeaders.Authorization, auth) }.bodyAsText(),
        )
        assertEquals(listOf("model3d"), listed.map { it.kind })

        assertEquals(HttpStatusCode.NoContent, client.delete(uploaded.url) { header(HttpHeaders.Authorization, auth) }.status)
    }

    @Test
    fun `uploading without a kind query parameter is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val patientResponse = client.post("/api/v1/clinics/$clinicId/patients") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest(name = "No Kind", age = "40", sex = "male")))
        }
        val patient = json.decodeFromString(PatientResponse.serializer(), patientResponse.bodyAsText())

        val response = client.post("/api/v1/clinics/$clinicId/patients/${patient.id}/files") {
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
    fun `a user without patients permission gets 403 uploading a file`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"pharmacist1","email":"pharmacist1@clinic.local","password":"pw123456","defaultRole":"PHARMACIST","permissions":["pharmacy"]}""",
            )
        }
        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("pharmacist1@clinic.local", "pw123456")))
        }
        val pharmacistToken = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/patients/some-id/files") {
            header(HttpHeaders.Authorization, "Bearer ${pharmacistToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
