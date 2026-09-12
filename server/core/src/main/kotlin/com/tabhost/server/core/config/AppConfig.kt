package com.tabhost.server.core.config

import java.time.ZoneId

/**
 * Server configuration, resolved once at startup from environment variables.
 *
 * Every setting has a safe local-development default so the server can start
 * with zero configuration, but production deployments (Honor Pad X9, a Mini PC,
 * a Linux host, or a VPS) are expected to override these via the environment —
 * nothing here is hard-coded into call sites.
 */
data class AppConfig(
    val environment: String,
    val serverName: String,
    val serverHost: String,
    val serverPort: Int,
    val timezone: String,
    val databasePath: String,
    val backupPath: String,
    val documentsPath: String,
    val jwtSecret: String,
    val tokenExpirationMinutes: Long,
    val refreshTokenValidityDays: Long,
    val adminBootstrapPassword: String,
    val logLevel: String,
    val logRetentionDays: Int,
    val authRateLimitPerMinute: Int,
    val maxRequestBodyBytes: Long,
) {
    val isProduction: Boolean get() = environment != "development"

    companion object {
        /**
         * @param env a lookup function for environment variables; overridable in tests
         *            so config loading never depends on mutating real process env vars.
         */
        fun load(env: (String) -> String? = System::getenv): AppConfig {
            val port = env("SERVER_PORT")?.toIntOrNull() ?: DEFAULT_PORT
            require(port in 1..65535) { "SERVER_PORT must be between 1 and 65535, was $port" }

            val tokenExpiration = env("TOKEN_EXPIRATION_MINUTES")?.toLongOrNull() ?: DEFAULT_TOKEN_EXPIRATION_MINUTES
            require(tokenExpiration > 0) { "TOKEN_EXPIRATION_MINUTES must be positive, was $tokenExpiration" }

            val refreshTokenDays = env("REFRESH_TOKEN_VALIDITY_DAYS")?.toLongOrNull() ?: DEFAULT_REFRESH_TOKEN_DAYS
            require(refreshTokenDays > 0) { "REFRESH_TOKEN_VALIDITY_DAYS must be positive, was $refreshTokenDays" }

            val logRetention = env("LOG_RETENTION_DAYS")?.toIntOrNull() ?: DEFAULT_LOG_RETENTION_DAYS
            require(logRetention > 0) { "LOG_RETENTION_DAYS must be positive, was $logRetention" }

            val authRateLimit = env("AUTH_RATE_LIMIT_PER_MINUTE")?.toIntOrNull() ?: DEFAULT_AUTH_RATE_LIMIT_PER_MINUTE
            require(authRateLimit > 0) { "AUTH_RATE_LIMIT_PER_MINUTE must be positive, was $authRateLimit" }

            val maxBodyBytes = env("MAX_REQUEST_BODY_BYTES")?.toLongOrNull() ?: DEFAULT_MAX_REQUEST_BODY_BYTES
            require(maxBodyBytes > 0) { "MAX_REQUEST_BODY_BYTES must be positive, was $maxBodyBytes" }

            val timezone = env("TIMEZONE") ?: DEFAULT_TIMEZONE
            runCatching { ZoneId.of(timezone) }
                .getOrElse { throw IllegalArgumentException("TIMEZONE '$timezone' is not a valid IANA zone id", it) }

            return AppConfig(
                environment = env("ENVIRONMENT") ?: DEFAULT_ENVIRONMENT,
                serverName = env("SERVER_NAME") ?: DEFAULT_SERVER_NAME,
                serverHost = env("SERVER_HOST") ?: DEFAULT_HOST,
                serverPort = port,
                timezone = timezone,
                databasePath = env("DATABASE_PATH") ?: DEFAULT_DATABASE_PATH,
                backupPath = env("BACKUP_PATH") ?: DEFAULT_BACKUP_PATH,
                documentsPath = env("DOCUMENTS_PATH") ?: DEFAULT_DOCUMENTS_PATH,
                jwtSecret = env("JWT_SECRET") ?: DEFAULT_DEV_JWT_SECRET,
                tokenExpirationMinutes = tokenExpiration,
                refreshTokenValidityDays = refreshTokenDays,
                adminBootstrapPassword = env("ADMIN_BOOTSTRAP_PASSWORD") ?: DEFAULT_DEV_ADMIN_PASSWORD,
                logLevel = env("LOG_LEVEL") ?: DEFAULT_LOG_LEVEL,
                logRetentionDays = logRetention,
                authRateLimitPerMinute = authRateLimit,
                maxRequestBodyBytes = maxBodyBytes,
            )
        }

        private const val DEFAULT_ENVIRONMENT = "development"
        private const val DEFAULT_SERVER_NAME = "Tab Host Clinic Server"
        private const val DEFAULT_HOST = "0.0.0.0"
        private const val DEFAULT_PORT = 8080
        private const val DEFAULT_TIMEZONE = "Asia/Baghdad"
        private const val DEFAULT_DATABASE_PATH = "./data/tabhost.db"
        private const val DEFAULT_BACKUP_PATH = "./backups"
        private const val DEFAULT_DOCUMENTS_PATH = "./documents"
        private const val DEFAULT_TOKEN_EXPIRATION_MINUTES = 15L
        private const val DEFAULT_REFRESH_TOKEN_DAYS = 30L
        private const val DEFAULT_LOG_LEVEL = "INFO"
        private const val DEFAULT_LOG_RETENTION_DAYS = 14
        private const val DEFAULT_AUTH_RATE_LIMIT_PER_MINUTE = 10
        private const val DEFAULT_MAX_REQUEST_BODY_BYTES = 1_048_576L // 1 MiB

        // Placeholders only: every non-development deployment (ENVIRONMENT != "development")
        // MUST set these explicitly — see AppConfig.isProduction and its startup check in :api.
        const val DEFAULT_DEV_JWT_SECRET = "dev-insecure-secret-change-me"
        const val DEFAULT_DEV_ADMIN_PASSWORD = "admin-change-me"
    }
}
