package com.tabhost.server.api

import com.tabhost.server.core.config.AppConfig
import kotlin.test.Test
import kotlin.test.assertFailsWith

class ApplicationSafetyTest {

    @Test
    fun `development mode never blocks startup, even with insecure defaults`() {
        val config = AppConfig.load(env = { null })
        validateProductionSafety(config)
    }

    @Test
    fun `production mode refuses to start with the default JWT secret`() {
        val config = AppConfig.load(env = { key -> if (key == "ENVIRONMENT") "production" else null })
        assertFailsWith<IllegalStateException> { validateProductionSafety(config) }
    }

    @Test
    fun `production mode refuses to start with the default admin bootstrap password`() {
        val config = AppConfig.load(
            env = { key ->
                when (key) {
                    "ENVIRONMENT" -> "production"
                    "JWT_SECRET" -> "a-real-production-secret"
                    else -> null
                }
            },
        )
        val error = assertFailsWith<IllegalStateException> { validateProductionSafety(config) }
        assert(error.message!!.contains("ADMIN_BOOTSTRAP_PASSWORD"))
    }

    @Test
    fun `production mode starts fine once both secrets are set explicitly`() {
        val config = AppConfig.load(
            env = { key ->
                when (key) {
                    "ENVIRONMENT" -> "production"
                    "JWT_SECRET" -> "a-real-production-secret"
                    "ADMIN_BOOTSTRAP_PASSWORD" -> "a-real-admin-password"
                    else -> null
                }
            },
        )
        validateProductionSafety(config)
    }
}
