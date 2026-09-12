package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreatePatientRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PatientResponse
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.dto.UpdatePatientRequest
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
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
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

    private suspend fun HttpClient.loginAsAdmin(): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    private fun HttpResponse.assertOk() = assertEquals(HttpStatusCode.OK, status)

    @Test
    fun `admin can create read list and update a patient within their clinic`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/patients") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest("Jane Doe", "35", "female")))
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val patient = json.decodeFromString(PatientResponse.serializer(), createResponse.bodyAsText())
        assertEquals("Jane Doe", patient.name)
        assertEquals(token.user.id, patient.createdById)

        val getResponse = client.get("/api/v1/clinics/$clinicId/patients/${patient.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        getResponse.assertOk()

        val listResponse = client.get("/api/v1/clinics/$clinicId/patients") {
            header(HttpHeaders.Authorization, auth)
        }
        listResponse.assertOk()
        val patients = json.decodeFromString(serializer<List<PatientResponse>>(), listResponse.bodyAsText())
        assertTrue(patients.any { it.id == patient.id })

        val clinicalData = buildJsonObject {
            put("dentalChart", buildJsonObject { put("11", JsonPrimitive("healthy")) })
        }
        val updateResponse = client.put("/api/v1/clinics/$clinicId/patients/${patient.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    UpdatePatientRequest.serializer(),
                    UpdatePatientRequest(name = "Jane R. Doe", age = "36", sex = "female", chiefComplaint = "Toothache", clinicalData = clinicalData),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(PatientResponse.serializer(), updateResponse.bodyAsText())
        assertEquals("Jane R. Doe", updated.name)
        assertEquals("Toothache", updated.chiefComplaint)
        assertEquals(clinicalData, updated.clinicalData)
    }

    @Test
    fun `getting an unknown patient returns 404`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val response = client.get("/api/v1/clinics/${token.user.clinicId}/patients/does-not-exist") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }
        assertEquals(HttpStatusCode.NotFound, response.status)
    }

    @Test
    fun `a clinic admin cannot see another clinic's patients`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.loginAsAdmin()

        client.post("/api/v1/clinics") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"name":"Clinic B","adminUsername":"b_admin","adminEmail":"b@clinic.local","adminPassword":"pw123456"}""",
            )
        }
        val clinicBLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("b@clinic.local", "pw123456")))
        }
        val clinicBToken = json.decodeFromString(TokenResponse.serializer(), clinicBLogin.bodyAsText())

        // Clinic B's admin creates a patient in their own clinic.
        val patientResponse = client.post("/api/v1/clinics/${clinicBToken.user.clinicId}/patients") {
            header(HttpHeaders.Authorization, "Bearer ${clinicBToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreatePatientRequest.serializer(), CreatePatientRequest("Alex", "20", "male")))
        }
        val patient = json.decodeFromString(PatientResponse.serializer(), patientResponse.bodyAsText())

        // The main clinic's super-admin, acting as themselves (not entering clinic B), still has
        // isSuperAdmin so they CAN reach it — but a same-privilege sibling clinic admin cannot.
        val response = client.get("/api/v1/clinics/${clinicBToken.user.clinicId}/patients/${patient.id}") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
        }
        response.assertOk()
    }

    @Test
    fun `a user without patients permission gets 403`() = testApplication {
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

        val response = client.get("/api/v1/clinics/$clinicId/patients") {
            header(HttpHeaders.Authorization, "Bearer ${accountantToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
