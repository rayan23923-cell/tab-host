package com.tabhost.server.core.config

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AppConfigTest {

    @Test
    fun `loads sane defaults when no environment variables are set`() {
        val config = AppConfig.load(env = { null })

        assertEquals("Tab Host Clinic Server", config.serverName)
        assertEquals("0.0.0.0", config.serverHost)
        assertEquals(8080, config.serverPort)
        assertEquals("Asia/Baghdad", config.timezone)
        assertEquals("./data/tabhost.db", config.databasePath)
        assertEquals("./backups", config.backupPath)
        assertEquals("./documents", config.documentsPath)
        assertEquals(15L, config.tokenExpirationMinutes)
        assertEquals(30L, config.refreshTokenValidityDays)
        assertEquals("INFO", config.logLevel)
        assertEquals(14, config.logRetentionDays)
        assertEquals(10, config.authRateLimitPerMinute)
        assertEquals(1_048_576L, config.maxRequestBodyBytes)
        assertEquals(false, config.isProduction)
    }

    @Test
    fun `overrides defaults from provided environment map`() {
        val env = mapOf(
            "SERVER_HOST" to "127.0.0.1",
            "SERVER_PORT" to "9090",
            "DATABASE_PATH" to "/var/lib/tabhost/db.sqlite",
            "LOG_LEVEL" to "DEBUG",
            "TIMEZONE" to "UTC",
            "SERVER_NAME" to "Clinic A",
            "REFRESH_TOKEN_VALIDITY_DAYS" to "7",
            "LOG_RETENTION_DAYS" to "30",
            "AUTH_RATE_LIMIT_PER_MINUTE" to "5",
            "MAX_REQUEST_BODY_BYTES" to "2048",
            "ENVIRONMENT" to "production",
        )

        val config = AppConfig.load(env = env::get)

        assertEquals("127.0.0.1", config.serverHost)
        assertEquals(9090, config.serverPort)
        assertEquals("/var/lib/tabhost/db.sqlite", config.databasePath)
        assertEquals("DEBUG", config.logLevel)
        assertEquals("UTC", config.timezone)
        assertEquals("Clinic A", config.serverName)
        assertEquals(7L, config.refreshTokenValidityDays)
        assertEquals(30, config.logRetentionDays)
        assertEquals(5, config.authRateLimitPerMinute)
        assertEquals(2048L, config.maxRequestBodyBytes)
        assertEquals(true, config.isProduction)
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

    @Test
    fun `rejects a non-positive refresh token validity`() {
        assertFailsWith<IllegalArgumentException> {
            AppConfig.load(env = { key -> if (key == "REFRESH_TOKEN_VALIDITY_DAYS") "-1" else null })
        }
    }

    @Test
    fun `rejects an invalid timezone`() {
        assertFailsWith<IllegalArgumentException> {
            AppConfig.load(env = { key -> if (key == "TIMEZONE") "Not/AZone" else null })
        }
    }

    @Test
    fun `rejects a non-positive max request body size`() {
        assertFailsWith<IllegalArgumentException> {
            AppConfig.load(env = { key -> if (key == "MAX_REQUEST_BODY_BYTES") "0" else null })
        }
    }
}
