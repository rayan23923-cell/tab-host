package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.RoleResponse
import com.clinicsystem.api.dto.RoleTemplateRequest
import com.clinicsystem.api.dto.RoleTemplateResponse
import com.clinicsystem.api.dto.TokenResponse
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
import kotlinx.serialization.serializer

class RoleRouteTest {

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
    fun `admin can list the fixed role catalog`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val response = client.get("/api/v1/roles") { header(HttpHeaders.Authorization, "Bearer ${token.accessToken}") }
        response.assertOk()
        val roles = json.decodeFromString(serializer<List<RoleResponse>>(), response.bodyAsText())
        assertTrue(roles.any { it.name == "DOCTOR" })
        assertTrue(roles.any { it.name == "XRAY_TECHNICIAN" })
        assertEquals(9, roles.size)
    }

    @Test
    fun `a role with no customization has no row in the clinic's template list`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.get("/api/v1/clinics/$clinicId/role-templates") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
        }
        response.assertOk()
        val templates = json.decodeFromString(serializer<List<RoleTemplateResponse>>(), response.bodyAsText())
        assertTrue(templates.isEmpty())
    }

    @Test
    fun `admin can customize and then re-fetch a role template`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val putResponse = client.put("/api/v1/clinics/$clinicId/role-templates/RECEPTION") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RoleTemplateRequest.serializer(), RoleTemplateRequest(permissions = listOf("patients", "queue"))))
        }
        putResponse.assertOk()
        val saved = json.decodeFromString(RoleTemplateResponse.serializer(), putResponse.bodyAsText())
        assertEquals("RECEPTION", saved.role)
        assertEquals(listOf("patients", "queue"), saved.permissions)

        val listResponse = client.get("/api/v1/clinics/$clinicId/role-templates") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()
        val templates = json.decodeFromString(serializer<List<RoleTemplateResponse>>(), listResponse.bodyAsText())
        assertEquals(1, templates.size)
        assertEquals("RECEPTION", templates.single().role)
    }

    @Test
    fun `putting an invalid role name is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val clinicId = token.user.clinicId

        val response = client.put("/api/v1/clinics/$clinicId/role-templates/NOT_A_ROLE") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RoleTemplateRequest.serializer(), RoleTemplateRequest(permissions = listOf("patients"))))
        }
        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `a user without system_users permission gets 403 on role templates`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception7","email":"reception7@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception7@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/role-templates") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
