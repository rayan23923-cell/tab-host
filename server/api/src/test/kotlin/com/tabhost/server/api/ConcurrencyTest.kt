package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import com.tabhost.server.api.dto.LoginRequest
import com.tabhost.server.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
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
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json

/**
 * Simulates roughly the clinic's actual scale (~10 devices) hitting the server at the same
 * moment, exercising the single-connection SQLite pool under real concurrent writes (each
 * login inserts a device row and a refresh-token row) and reads — not a stress test, just
 * proof that 10 concurrent clients don't corrupt data or crash the single connection.
 */
class ConcurrencyTest {

    private lateinit var dbFile: File
    private val json = Json { ignoreUnknownKeys = true }
    private val clientCount = 10

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    @Test
    fun `10 concurrent clients can all log in without errors or duplicate tokens`() = testApplication {
        installTestApp(dbFile)

        val results = coroutineScope {
            (1..clientCount).map { index ->
                async { loginAs(client, "TABLET", "client-$index") }
            }.awaitAll()
        }

        results.forEach { assertEquals(HttpStatusCode.OK, it.status) }
        val refreshTokens = results.map { it.refreshToken }
        assertEquals(clientCount, refreshTokens.toSet().size, "every concurrent login must get its own distinct refresh token")
    }

    @Test
    fun `10 concurrent authenticated reads all succeed`() = testApplication {
        installTestApp(dbFile)
        val login = loginAs(client, "TABLET", "seed")
        assertEquals(HttpStatusCode.OK, login.status)

        val statuses = coroutineScope {
            (1..clientCount).map {
                async {
                    client.get("/api/v1/users") { header(HttpHeaders.Authorization, "Bearer ${login.accessToken}") }.status
                }
            }.awaitAll()
        }

        statuses.forEach { assertEquals(HttpStatusCode.OK, it) }
    }

    private data class LoginOutcome(val status: HttpStatusCode, val accessToken: String, val refreshToken: String)

    private suspend fun loginAs(client: HttpClient, deviceType: String, deviceName: String): LoginOutcome {
        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    LoginRequest.serializer(),
                    LoginRequest("admin", TestSupport.ADMIN_PASSWORD, deviceType, deviceName),
                ),
            )
        }
        val body = runCatching { json.decodeFromString(TokenResponse.serializer(), response.bodyAsText()) }.getOrNull()
        return LoginOutcome(response.status, body?.accessToken.orEmpty(), body?.refreshToken.orEmpty())
    }
}
