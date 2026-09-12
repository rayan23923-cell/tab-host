package com.tabhost.server.api

import com.tabhost.server.api.TestSupport.installTestApp
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class HealthRouteTest {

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
    fun `health endpoint reports server and database up after migrations run`() = testApplication {
        installTestApp(dbFile)

        val response = client.get("/health")

        assertEquals(HttpStatusCode.OK, response.status)
        val body = response.bodyAsText()
        assertTrue(body.contains("\"server\":\"UP\""))
        assertTrue(body.contains("\"database\":\"UP\""))
    }

    @Test
    fun `versioned ping endpoint responds`() = testApplication {
        installTestApp(dbFile)

        val response = client.get("/api/v1/ping")

        assertEquals(HttpStatusCode.OK, response.status)
        assertTrue(response.bodyAsText().contains("pong"))
    }
}
