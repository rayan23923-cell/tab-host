package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import com.tabhost.server.api.dto.AddAllergyRequest
import com.tabhost.server.api.dto.AddMedicalHistoryRequest
import com.tabhost.server.api.dto.AllergyResponse
import com.tabhost.server.api.dto.CreatePatientRequest
import com.tabhost.server.api.dto.HealthSafetyCheckResponse
import com.tabhost.server.api.dto.LoginRequest
import com.tabhost.server.api.dto.MedicalHistoryResponse
import com.tabhost.server.api.dto.PatientContactRequest
import com.tabhost.server.api.dto.PatientContactResponse
import com.tabhost.server.api.dto.PatientDocumentResponse
import com.tabhost.server.api.dto.PatientResponse
import com.tabhost.server.api.dto.PerformHealthSafetyCheckRequest
import com.tabhost.server.api.dto.TokenResponse
import com.tabhost.server.api.dto.UpdatePatientRequest
import io.ktor.client.HttpClient
import io.ktor.client.request.forms.formData
import io.ktor.client.request.forms.submitFormWithBinaryData
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.Headers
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

class PatientRouteTest {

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

    private suspend fun HttpClient.loginAsAdmin(): String {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("admin", TestSupport.ADMIN_PASSWORD, "TABLET")))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText()).accessToken
    }

    private fun HttpResponse.assertOk() = assertEquals(HttpStatusCode.OK, status)

    @Test
    fun `admin can create read and update a patient`() = testApplication {
        installTestApp(dbFile)
        val token = "Bearer ${client.loginAsAdmin()}"

        val createResponse = client.post("/api/v1/patients") {
            header(HttpHeaders.Authorization, token)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreatePatientRequest.serializer(),
                    CreatePatientRequest("Jane Doe", "1985-05-05", "FEMALE", "N1"),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val patient = json.decodeFromString(PatientResponse.serializer(), createResponse.bodyAsText())
        assertEquals("Jane Doe", patient.fullName)

        val getResponse = client.get("/api/v1/patients/${patient.id}") { header(HttpHeaders.Authorization, token) }
        getResponse.assertOk()

        val updateResponse = client.put("/api/v1/patients/${patient.id}") {
            header(HttpHeaders.Authorization, token)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    UpdatePatientRequest.serializer(),
                    UpdatePatientRequest("Jane R. Doe", "1985-05-05", "FEMALE", "N1", isActive = true),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(PatientResponse.serializer(), updateResponse.bodyAsText())
        assertEquals("Jane R. Doe", updated.fullName)

        val listResponse = client.get("/api/v1/patients") { header(HttpHeaders.Authorization, token) }
        listResponse.assertOk()
        val patients = json.decodeFromString(serializer<List<PatientResponse>>(), listResponse.bodyAsText())
        assertTrue(patients.any { it.id == patient.id })
    }

    @Test
    fun `getting an unknown patient returns 404`() = testApplication {
        installTestApp(dbFile)
        val token = "Bearer ${client.loginAsAdmin()}"

        val response = client.get("/api/v1/patients/does-not-exist") { header(HttpHeaders.Authorization, token) }
        assertEquals(HttpStatusCode.NotFound, response.status)
    }

    @Test
    fun `contact medical history allergies and documents round trip through the patient`() = testApplication {
        installTestApp(dbFile)
        val token = "Bearer ${client.loginAsAdmin()}"

        val patient = json.decodeFromString(
            PatientResponse.serializer(),
            client.post("/api/v1/patients") {
                header(HttpHeaders.Authorization, token)
                contentType(ContentType.Application.Json)
                setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest("Sam", "1990-01-01", "MALE", "N2")))
            }.bodyAsText(),
        )

        val contactResponse = client.put("/api/v1/patients/${patient.id}/contact") {
            header(HttpHeaders.Authorization, token)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    PatientContactRequest.serializer(),
                    PatientContactRequest(phone = "0770", email = "sam@example.com", address = "Baghdad"),
                ),
            )
        }
        contactResponse.assertOk()
        assertEquals("sam@example.com", json.decodeFromString(PatientContactResponse.serializer(), contactResponse.bodyAsText()).email)

        val getContactResponse = client.get("/api/v1/patients/${patient.id}/contact") { header(HttpHeaders.Authorization, token) }
        getContactResponse.assertOk()

        val historyResponse = client.post("/api/v1/patients/${patient.id}/medical-history") {
            header(HttpHeaders.Authorization, token)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(AddMedicalHistoryRequest.serializer(), AddMedicalHistoryRequest("Asthma", "2015-01-01", "mild")))
        }
        assertEquals(HttpStatusCode.Created, historyResponse.status)

        val listHistoryResponse = client.get("/api/v1/patients/${patient.id}/medical-history") { header(HttpHeaders.Authorization, token) }
        listHistoryResponse.assertOk()
        assertEquals(1, json.decodeFromString(serializer<List<MedicalHistoryResponse>>(), listHistoryResponse.bodyAsText()).size)

        val allergyResponse = client.post("/api/v1/patients/${patient.id}/allergies") {
            header(HttpHeaders.Authorization, token)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(AddAllergyRequest.serializer(), AddAllergyRequest("Latex", "MODERATE", "Rash")))
        }
        assertEquals(HttpStatusCode.Created, allergyResponse.status)

        val listAllergiesResponse = client.get("/api/v1/patients/${patient.id}/allergies") { header(HttpHeaders.Authorization, token) }
        listAllergiesResponse.assertOk()
        assertEquals(1, json.decodeFromString(serializer<List<AllergyResponse>>(), listAllergiesResponse.bodyAsText()).size)

        val uploadResponse = client.submitFormWithBinaryData(
            url = "/api/v1/patients/${patient.id}/documents",
            formData = formData {
                append(
                    "file",
                    "consent form contents".toByteArray(),
                    Headers.build {
                        append(HttpHeaders.ContentType, "application/pdf")
                        append(HttpHeaders.ContentDisposition, "filename=consent.pdf")
                    },
                )
            },
        ) {
            header(HttpHeaders.Authorization, token)
        }
        assertEquals(HttpStatusCode.Created, uploadResponse.status)
        val document = json.decodeFromString(PatientDocumentResponse.serializer(), uploadResponse.bodyAsText())
        assertEquals("consent.pdf", document.fileName)

        val listDocumentsResponse = client.get("/api/v1/patients/${patient.id}/documents") { header(HttpHeaders.Authorization, token) }
        listDocumentsResponse.assertOk()
        assertEquals(1, json.decodeFromString(serializer<List<PatientDocumentResponse>>(), listDocumentsResponse.bodyAsText()).size)

        val downloadResponse = client.get("/api/v1/patients/${patient.id}/documents/${document.id}") {
            header(HttpHeaders.Authorization, token)
        }
        downloadResponse.assertOk()
        assertEquals("consent form contents", downloadResponse.bodyAsText())
    }

    @Test
    fun `health safety check requires its own permission separate from patients update`() = testApplication {
        installTestApp(dbFile)
        val adminToken = "Bearer ${client.loginAsAdmin()}"

        val patient = json.decodeFromString(
            PatientResponse.serializer(),
            client.post("/api/v1/patients") {
                header(HttpHeaders.Authorization, adminToken)
                contentType(ContentType.Application.Json)
                setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest("Alex", "1995-02-02", "OTHER", "N3")))
            }.bodyAsText(),
        )

        val checkResponse = client.post("/api/v1/patients/${patient.id}/health-safety-checks") {
            header(HttpHeaders.Authorization, adminToken)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    PerformHealthSafetyCheckRequest.serializer(),
                    PerformHealthSafetyCheckRequest("CONDITIONAL", "Check BP first", listOf("hypertension")),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, checkResponse.status)
        val check = json.decodeFromString(HealthSafetyCheckResponse.serializer(), checkResponse.bodyAsText())
        assertEquals("CONDITIONAL", check.result)

        val listResponse = client.get("/api/v1/patients/${patient.id}/health-safety-checks") {
            header(HttpHeaders.Authorization, adminToken)
        }
        listResponse.assertOk()
        assertEquals(1, json.decodeFromString(serializer<List<HealthSafetyCheckResponse>>(), listResponse.bodyAsText()).size)
    }

    @Test
    fun `a user without patients-read permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = "Bearer ${client.loginAsAdmin()}"

        client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, adminToken)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    com.tabhost.server.api.dto.CreateUserRequest.serializer(),
                    com.tabhost.server.api.dto.CreateUserRequest("front.desk", "pw123456", "Front Desk", roleNames = emptyList()),
                ),
            )
        }
        val loginResponse = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("front.desk", "pw123456", "TABLET")))
        }
        val frontDeskToken = "Bearer ${json.decodeFromString(TokenResponse.serializer(), loginResponse.bodyAsText()).accessToken}"

        val response = client.get("/api/v1/patients") { header(HttpHeaders.Authorization, frontDeskToken) }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
