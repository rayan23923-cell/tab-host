package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import com.tabhost.server.api.dto.LoginRequest
import com.tabhost.server.api.dto.LogoutRequest
import com.tabhost.server.api.dto.RefreshRequest
import com.tabhost.server.api.dto.TokenResponse
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json

class AuthRouteTest {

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

    @Test
    fun `login with the bootstrapped admin succeeds and returns tokens`() = testApplication {
        installTestApp(dbFile)

        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    LoginRequest.serializer(),
                    LoginRequest("admin", TestSupport.ADMIN_PASSWORD, "TABLET", "Honor Pad X9"),
                ),
            )
        }

        assertEquals(HttpStatusCode.OK, response.status)
        val body = json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
        assertEquals("admin", body.user.username)
        assertTrue("ADMIN" in body.user.roles)
        assertTrue(body.accessToken.isNotBlank())
    }

    @Test
    fun `login with wrong password returns the unified 401 error envelope`() = testApplication {
        installTestApp(dbFile)

        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("admin", "wrong", "TABLET")))
        }

        assertEquals(HttpStatusCode.Unauthorized, response.status)
        val body = response.bodyAsText()
        assertTrue(body.contains("\"success\":false"))
        assertTrue(body.contains("INVALID_CREDENTIALS"))
    }

    @Test
    fun `refresh issues a new access token and invalidates the old refresh token`() = testApplication {
        installTestApp(dbFile)

        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("admin", TestSupport.ADMIN_PASSWORD, "TABLET")))
        }
        val loginBody = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())

        val refreshResponse = client.post("/api/v1/auth/refresh") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RefreshRequest.serializer(), RefreshRequest(loginBody.refreshToken)))
        }
        assertEquals(HttpStatusCode.OK, refreshResponse.status)
        val refreshedBody = json.decodeFromString(TokenResponse.serializer(), refreshResponse.bodyAsText())
        assertNotEquals(loginBody.refreshToken, refreshedBody.refreshToken)

        val reuseResponse = client.post("/api/v1/auth/refresh") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RefreshRequest.serializer(), RefreshRequest(loginBody.refreshToken)))
        }
        assertEquals(HttpStatusCode.Unauthorized, reuseResponse.status)
    }

    @Test
    fun `logout revokes the refresh token`() = testApplication {
        installTestApp(dbFile)

        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("admin", TestSupport.ADMIN_PASSWORD, "TABLET")))
        }
        val loginBody = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())

        val logoutResponse = client.post("/api/v1/auth/logout") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LogoutRequest.serializer(), LogoutRequest(loginBody.refreshToken)))
        }
        assertEquals(HttpStatusCode.NoContent, logoutResponse.status)

        val refreshResponse = client.post("/api/v1/auth/refresh") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RefreshRequest.serializer(), RefreshRequest(loginBody.refreshToken)))
        }
        assertEquals(HttpStatusCode.Unauthorized, refreshResponse.status)
    }

    @Test
    fun `a protected endpoint without a token is rejected with 401`() = testApplication {
        installTestApp(dbFile)

        val response = client.get("/api/v1/users")

        assertEquals(HttpStatusCode.Unauthorized, response.status)
    }
}
