package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import com.tabhost.server.api.dto.LoginRequest
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json

class RateLimitTest {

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
    fun `repeated login attempts eventually get rate limited`() = testApplication {
        installTestApp(dbFile) // default AUTH_RATE_LIMIT_PER_MINUTE is 10

        val statuses = (1..15).map {
            val response = client.post("/api/v1/auth/login") {
                contentType(ContentType.Application.Json)
                setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("admin", "wrong-password", "TABLET")))
            }
            response.status
        }

        assertTrue(HttpStatusCode.Unauthorized in statuses, "some early attempts should just be rejected as bad credentials")
        assertTrue(HttpStatusCode.TooManyRequests in statuses, "attempts beyond the per-minute limit should be rate limited")
    }
}
