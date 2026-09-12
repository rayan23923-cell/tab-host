package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.CreateTodoItemRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.MedicalConditionRequest
import com.clinicsystem.api.dto.MedicalConditionResponse
import com.clinicsystem.api.dto.NoteRequest
import com.clinicsystem.api.dto.NoteResponse
import com.clinicsystem.api.dto.OralConditionRequest
import com.clinicsystem.api.dto.OralConditionResponse
import com.clinicsystem.api.dto.TodoItemResponse
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.dto.UpdateTodoItemRequest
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

class ConditionsAndNotesRouteTest {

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
    fun `admin can manage medical and oral conditions`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val medResponse = client.post("/api/v1/clinics/$clinicId/medical-conditions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(MedicalConditionRequest.serializer(), MedicalConditionRequest(name = "Diabetes", category = "Chronic")))
        }
        assertEquals(HttpStatusCode.Created, medResponse.status)
        val medCondition = json.decodeFromString(MedicalConditionResponse.serializer(), medResponse.bodyAsText())

        client.get("/api/v1/clinics/$clinicId/medical-conditions") { header(HttpHeaders.Authorization, auth) }.assertOk()

        val deleteMed = client.delete("/api/v1/clinics/$clinicId/medical-conditions/${medCondition.id}") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteMed.status)

        val oralResponse = client.post("/api/v1/clinics/$clinicId/oral-conditions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(OralConditionRequest.serializer(), OralConditionRequest(name = "Gingivitis", category = "Gum")))
        }
        assertEquals(HttpStatusCode.Created, oralResponse.status)
        val oralCondition = json.decodeFromString(OralConditionResponse.serializer(), oralResponse.bodyAsText())
        assertEquals("Gum", oralCondition.category)
    }

    @Test
    fun `admin can manage notes and todos`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val noteResponse = client.post("/api/v1/clinics/$clinicId/notes") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(NoteRequest.serializer(), NoteRequest(title = "Reminder", content = "Call supplier")))
        }
        assertEquals(HttpStatusCode.Created, noteResponse.status)
        val note = json.decodeFromString(NoteResponse.serializer(), noteResponse.bodyAsText())

        val updateNote = client.put("/api/v1/clinics/$clinicId/notes/${note.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(NoteRequest.serializer(), NoteRequest(title = "Reminder 2", content = "Called")))
        }
        updateNote.assertOk()
        val updatedNote = json.decodeFromString(NoteResponse.serializer(), updateNote.bodyAsText())
        assertEquals("Reminder 2", updatedNote.title)

        val todoResponse = client.post("/api/v1/clinics/$clinicId/todos") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreateTodoItemRequest.serializer(), CreateTodoItemRequest(title = "Restock gloves")))
        }
        assertEquals(HttpStatusCode.Created, todoResponse.status)
        val todo = json.decodeFromString(TodoItemResponse.serializer(), todoResponse.bodyAsText())
        assertEquals(false, todo.isCompleted)

        val toggleTodo = client.put("/api/v1/clinics/$clinicId/todos/${todo.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(UpdateTodoItemRequest.serializer(), UpdateTodoItemRequest(isCompleted = true)))
        }
        toggleTodo.assertOk()
        val toggled = json.decodeFromString(TodoItemResponse.serializer(), toggleTodo.bodyAsText())
        assertEquals(true, toggled.isCompleted)

        client.get("/api/v1/clinics/$clinicId/todos") { header(HttpHeaders.Authorization, auth) }.assertOk()
    }

    @Test
    fun `a user without notes permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception5","email":"reception5@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception5@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/notes") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
