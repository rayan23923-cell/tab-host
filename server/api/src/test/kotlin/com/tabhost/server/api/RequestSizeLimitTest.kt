package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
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
import kotlin.test.assertEquals

class RequestSizeLimitTest {

    private lateinit var dbFile: File

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    @Test
    fun `a request body larger than the configured limit is rejected with 413`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("MAX_REQUEST_BODY_BYTES" to "100"))

        val oversizedBody = "{\"username\":\"" + "a".repeat(500) + "\",\"password\":\"x\",\"deviceType\":\"TABLET\"}"

        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(oversizedBody)
        }

        assertEquals(HttpStatusCode.PayloadTooLarge, response.status)
    }

    @Test
    fun `a normal-sized request body is accepted`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("MAX_REQUEST_BODY_BYTES" to "100"))

        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody("{\"username\":\"admin\",\"password\":\"wrong\",\"deviceType\":\"TABLET\"}")
        }

        assertEquals(HttpStatusCode.Unauthorized, response.status)
    }
}
