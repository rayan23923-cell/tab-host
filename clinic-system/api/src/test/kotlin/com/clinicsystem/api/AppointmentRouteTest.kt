package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.AppointmentResponse
import com.clinicsystem.api.dto.CreateAppointmentRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.dto.UpdateAppointmentRequest
import com.clinicsystem.api.dto.UpdateAppointmentStatusRequest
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
import java.time.Instant
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class AppointmentRouteTest {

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
    fun `admin can create list get update and delete an appointment`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/appointments") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateAppointmentRequest.serializer(),
                    CreateAppointmentRequest(patientName = "Jane Doe", scheduledAt = Instant.now().plusSeconds(3600).toString()),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val appointment = json.decodeFromString(AppointmentResponse.serializer(), createResponse.bodyAsText())
        assertEquals("Jane Doe", appointment.patientName)
        assertEquals("scheduled", appointment.status)
        assertEquals(null, appointment.reminderSentAt)

        val getResponse = client.get("/api/v1/clinics/$clinicId/appointments/${appointment.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        getResponse.assertOk()

        val listResponse = client.get("/api/v1/clinics/$clinicId/appointments") {
            header(HttpHeaders.Authorization, auth)
        }
        listResponse.assertOk()
        val appointments = json.decodeFromString(serializer<List<AppointmentResponse>>(), listResponse.bodyAsText())
        assertTrue(appointments.any { it.id == appointment.id })

        val updateResponse = client.put("/api/v1/clinics/$clinicId/appointments/${appointment.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    UpdateAppointmentRequest.serializer(),
                    UpdateAppointmentRequest(
                        patientName = "Jane Doe",
                        doctorName = "Dr. Smith",
                        scheduledAt = Instant.now().plusSeconds(7200).toString(),
                        durationMinutes = 45,
                        notes = "bring x-rays",
                    ),
                ),
            )
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(AppointmentResponse.serializer(), updateResponse.bodyAsText())
        assertEquals("Dr. Smith", updated.doctorName)
        assertEquals(45, updated.durationMinutes)

        val statusResponse = client.put("/api/v1/clinics/$clinicId/appointments/${appointment.id}/status") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(UpdateAppointmentStatusRequest.serializer(), UpdateAppointmentStatusRequest("confirmed")))
        }
        statusResponse.assertOk()
        assertEquals("confirmed", json.decodeFromString(AppointmentResponse.serializer(), statusResponse.bodyAsText()).status)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/appointments/${appointment.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val getAfterDelete = client.get("/api/v1/clinics/$clinicId/appointments/${appointment.id}") {
            header(HttpHeaders.Authorization, auth)
        }
        assertEquals(HttpStatusCode.NotFound, getAfterDelete.status)
    }

    @Test
    fun `due-reminders only returns upcoming appointments that have not been reminded yet`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        suspend fun create(scheduledAt: String) = client.post("/api/v1/clinics/$clinicId/appointments") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateAppointmentRequest.serializer(),
                    CreateAppointmentRequest(patientName = "Jane Doe", scheduledAt = scheduledAt),
                ),
            )
        }.let { json.decodeFromString(AppointmentResponse.serializer(), it.bodyAsText()) }

        val soon = create(Instant.now().plusSeconds(1800).toString())
        create(Instant.now().plusSeconds(1_000_000).toString()) // too far in the future

        val dueResponse = client.get("/api/v1/clinics/$clinicId/appointments/due-reminders?withinHours=1") {
            header(HttpHeaders.Authorization, auth)
        }
        dueResponse.assertOk()
        val due = json.decodeFromString(serializer<List<AppointmentResponse>>(), dueResponse.bodyAsText())
        assertEquals(listOf(soon.id), due.map { it.id })

        val markSentResponse = client.put("/api/v1/clinics/$clinicId/appointments/${soon.id}/reminder-sent") {
            header(HttpHeaders.Authorization, auth)
        }
        markSentResponse.assertOk()

        val dueAfter = client.get("/api/v1/clinics/$clinicId/appointments/due-reminders?withinHours=1") {
            header(HttpHeaders.Authorization, auth)
        }
        assertTrue(json.decodeFromString(serializer<List<AppointmentResponse>>(), dueAfter.bodyAsText()).isEmpty())
    }

    @Test
    fun `a user without appointments permission gets 403`() = testApplication {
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

        val response = client.get("/api/v1/clinics/$clinicId/appointments") {
            header(HttpHeaders.Authorization, "Bearer ${accountantToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
