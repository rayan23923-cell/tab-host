package com.tabhost.server.api

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.migration.MigrationRunner
import com.tabhost.server.database.migration.Migrations
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.testApplication
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class HealthRouteTest {

    private lateinit var dbFile: java.io.File

    @BeforeTest
    fun setUp() {
        dbFile = Files.createTempFile("tabhost-api-test", ".db").toFile()
        dbFile.delete()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    @Test
    fun `health endpoint reports server and database up after migrations run`() = testApplication {
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(Migrations.all())

        application { module(dataSource) }

        val response = client.get("/health")

        assertEquals(HttpStatusCode.OK, response.status)
        val body = response.bodyAsText()
        assertTrue(body.contains("\"server\":\"UP\""))
        assertTrue(body.contains("\"database\":\"UP\""))
    }

    @Test
    fun `versioned ping endpoint responds`() = testApplication {
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(Migrations.all())

        application { module(dataSource) }

        val response = client.get("/api/v1/ping")

        assertEquals(HttpStatusCode.OK, response.status)
        assertTrue(response.bodyAsText().contains("pong"))
    }
}
