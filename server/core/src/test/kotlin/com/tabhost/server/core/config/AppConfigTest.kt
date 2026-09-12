package com.tabhost.server.core.config

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AppConfigTest {

    @Test
    fun `loads sane defaults when no environment variables are set`() {
        val config = AppConfig.load(env = { null })

        assertEquals("0.0.0.0", config.serverHost)
        assertEquals(8080, config.serverPort)
        assertEquals("./data/tabhost.db", config.databasePath)
        assertEquals("./backups", config.backupPath)
        assertEquals(15L, config.tokenExpirationMinutes)
        assertEquals("INFO", config.logLevel)
    }

    @Test
    fun `overrides defaults from provided environment map`() {
        val env = mapOf(
            "SERVER_HOST" to "127.0.0.1",
            "SERVER_PORT" to "9090",
            "DATABASE_PATH" to "/var/lib/tabhost/db.sqlite",
            "LOG_LEVEL" to "DEBUG",
        )

        val config = AppConfig.load(env = env::get)

        assertEquals("127.0.0.1", config.serverHost)
        assertEquals(9090, config.serverPort)
        assertEquals("/var/lib/tabhost/db.sqlite", config.databasePath)
        assertEquals("DEBUG", config.logLevel)
    }

    @Test
    fun `rejects an out-of-range port`() {
        assertFailsWith<IllegalArgumentException> {
            AppConfig.load(env = { key -> if (key == "SERVER_PORT") "99999" else null })
        }
    }

    @Test
    fun `rejects a non-positive token expiration`() {
        assertFailsWith<IllegalArgumentException> {
            AppConfig.load(env = { key -> if (key == "TOKEN_EXPIRATION_MINUTES") "0" else null })
        }
    }
}
