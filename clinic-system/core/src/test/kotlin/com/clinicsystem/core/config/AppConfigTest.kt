package com.clinicsystem.core.config

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class AppConfigTest {

    @Test
    fun `loads sane defaults when no environment variables are set`() {
        val config = AppConfig.load(env = { null })

        assertEquals("Clinic System Server", config.serverName)
        assertEquals("0.0.0.0", config.serverHost)
        assertEquals(8080, config.serverPort)
        assertEquals("Asia/Baghdad", config.timezone)
        assertEquals("./data/clinicsystem.db", config.databasePath)
        assertEquals("admin@clinic.local", config.adminBootstrapEmail)
        assertEquals(15L, config.tokenExpirationMinutes)
        assertEquals(30L, config.refreshTokenValidityDays)
        assertEquals("INFO", config.logLevel)
        assertEquals(14, config.logRetentionDays)
        assertEquals(10, config.authRateLimitPerMinute)
        assertEquals(1_048_576L, config.maxRequestBodyBytes)
        assertEquals(false, config.isProduction)
        assertEquals(false, config.aiEnabled)
        assertEquals(null, config.anthropicApiKey)
        assertEquals("claude-opus-5", config.aiModel)
    }

    @Test
    fun `overrides defaults from provided environment map`() {
        val env = mapOf(
            "SERVER_HOST" to "127.0.0.1",
            "SERVER_PORT" to "9090",
            "DATABASE_PATH" to "/var/lib/clinicsystem/db.sqlite",
            "LOG_LEVEL" to "DEBUG",
            "TIMEZONE" to "UTC",
            "SERVER_NAME" to "Clinic A",
            "REFRESH_TOKEN_VALIDITY_DAYS" to "7",
            "LOG_RETENTION_DAYS" to "30",
            "AUTH_RATE_LIMIT_PER_MINUTE" to "5",
            "MAX_REQUEST_BODY_BYTES" to "2048",
            "ENVIRONMENT" to "production",
            "AI_ENABLED" to "true",
            "ANTHROPIC_API_KEY" to "sk-ant-test-key",
            "AI_MODEL" to "claude-sonnet-5",
        )

        val config = AppConfig.load(env = env::get)

        assertEquals("127.0.0.1", config.serverHost)
        assertEquals(9090, config.serverPort)
        assertEquals("/var/lib/clinicsystem/db.sqlite", config.databasePath)
        assertEquals("DEBUG", config.logLevel)
        assertEquals("UTC", config.timezone)
        assertEquals("Clinic A", config.serverName)
        assertEquals(7L, config.refreshTokenValidityDays)
        assertEquals(30, config.logRetentionDays)
        assertEquals(5, config.authRateLimitPerMinute)
        assertEquals(2048L, config.maxRequestBodyBytes)
        assertEquals(true, config.isProduction)
        assertEquals(true, config.aiEnabled)
        assertEquals("sk-ant-test-key", config.anthropicApiKey)
        assertEquals("claude-sonnet-5", config.aiModel)
    }

    @Test
    fun `treats a blank Anthropic API key as unset`() {
        val config = AppConfig.load(env = { key -> if (key == "ANTHROPIC_API_KEY") "   " else null })

        assertEquals(null, config.anthropicApiKey)
    }

    @Test
    fun `rejects a non-boolean AI_ENABLED value`() {
        val config = AppConfig.load(env = { key -> if (key == "AI_ENABLED") "not-a-boolean" else null })

        // toBooleanStrictOrNull() returns null for anything but "true"/"false" — falls back to
        // the safe default rather than a startup failure, since AI is optional, not security-
        // critical like JWT_SECRET.
        assertEquals(false, config.aiEnabled)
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
