package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import com.tabhost.server.api.dto.CreateRoleRequest
import com.tabhost.server.api.dto.CreateUserRequest
import com.tabhost.server.api.dto.GrantPermissionRequest
import com.tabhost.server.api.dto.LoginRequest
import com.tabhost.server.api.dto.RoleResponse
import com.tabhost.server.api.dto.TokenResponse
import com.tabhost.server.api.dto.UserResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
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

class UsersRolesRouteTest {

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
    fun `admin can list users and see itself`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val response = client.get("/api/v1/users") { header(HttpHeaders.Authorization, "Bearer $token") }

        response.assertOk()
        val users = json.decodeFromString(serializer<List<UserResponse>>(), response.bodyAsText())
        assertTrue(users.any { it.username == "admin" && "ADMIN" in it.roles })
    }

    @Test
    fun `admin can create a user with roles and that user can then log in`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val createResponse = client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, "Bearer $token")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateUserRequest.serializer(),
                    CreateUserRequest("dr.smith", "s3cret-pass", "Dr Smith", roleNames = listOf("ADMIN")),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)

        val loginResponse = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("dr.smith", "s3cret-pass", "TABLET")))
        }
        loginResponse.assertOk()
    }

    @Test
    fun `creating a user with an unknown role is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val response = client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, "Bearer $token")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateUserRequest.serializer(),
                    CreateUserRequest("nobody", "pw", "Nobody", roleNames = listOf("DOES_NOT_EXIST")),
                ),
            )
        }
        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `creating a user with a too-short password is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()

        val response = client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, "Bearer $token")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateUserRequest.serializer(),
                    CreateUserRequest("shortpw", "1234567", "Short Password", roleNames = emptyList()),
                ),
            )
        }
        assertEquals(HttpStatusCode.BadRequest, response.status)
        assertTrue(response.bodyAsText().contains("PASSWORD_TOO_SHORT"))
    }

    @Test
    fun `a user without users-manage permission gets 403 from an admin endpoint`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()

        client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, "Bearer $adminToken")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateUserRequest.serializer(),
                    CreateUserRequest("front.desk", "pw123456", "Front Desk", roleNames = emptyList()),
                ),
            )
        }

        val loginResponse = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("front.desk", "pw123456", "TABLET")))
        }
        val frontDeskToken = json.decodeFromString(TokenResponse.serializer(), loginResponse.bodyAsText()).accessToken

        val response = client.get("/api/v1/users") { header(HttpHeaders.Authorization, "Bearer $frontDeskToken") }

        assertEquals(HttpStatusCode.Forbidden, response.status)
    }

    @Test
    fun `admin can create a role grant it a permission and assign it to a user`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val authHeader = "Bearer $adminToken"

        val roleResponse = client.post("/api/v1/roles") {
            header(HttpHeaders.Authorization, authHeader)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(CreateRoleRequest.serializer(), CreateRoleRequest("RECEPTIONIST", "Front desk staff")))
        }
        assertEquals(HttpStatusCode.Created, roleResponse.status)
        val role = json.decodeFromString(RoleResponse.serializer(), roleResponse.bodyAsText())
        assertTrue(role.permissions.isEmpty())

        val grantResponse = client.post("/api/v1/roles/${role.id}/permissions") {
            header(HttpHeaders.Authorization, authHeader)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(GrantPermissionRequest.serializer(), GrantPermissionRequest("users.manage")))
        }
        grantResponse.assertOk()
        val updatedRole = json.decodeFromString(RoleResponse.serializer(), grantResponse.bodyAsText())
        assertTrue("users.manage" in updatedRole.permissions)

        client.post("/api/v1/users") {
            header(HttpHeaders.Authorization, authHeader)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateUserRequest.serializer(),
                    CreateUserRequest("reception1", "pw123456", "Reception One", roleNames = listOf("RECEPTIONIST")),
                ),
            )
        }
        val loginResponse = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception1", "pw123456", "TABLET")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), loginResponse.bodyAsText()).accessToken

        // RECEPTIONIST now carries users.manage (via the grant above), so this must succeed.
        val response = client.get("/api/v1/users") { header(HttpHeaders.Authorization, "Bearer $receptionToken") }
        response.assertOk()
    }
}
