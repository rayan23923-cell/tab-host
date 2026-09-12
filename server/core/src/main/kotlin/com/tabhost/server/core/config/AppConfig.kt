package com.tabhost.server.core.config

/**
 * Server configuration, resolved once at startup from environment variables.
 *
 * Every setting has a safe local-development default so the server can start
 * with zero configuration, but production deployments (Honor Pad X9, a Mini PC,
 * a Linux host, or a VPS) are expected to override these via the environment —
 * nothing here is hard-coded into call sites.
 */
data class AppConfig(
    val serverHost: String,
    val serverPort: Int,
    val databasePath: String,
    val backupPath: String,
    val jwtSecret: String,
    val tokenExpirationMinutes: Long,
    val logLevel: String,
) {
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

            return AppConfig(
                serverHost = env("SERVER_HOST") ?: DEFAULT_HOST,
                serverPort = port,
                databasePath = env("DATABASE_PATH") ?: DEFAULT_DATABASE_PATH,
                backupPath = env("BACKUP_PATH") ?: DEFAULT_BACKUP_PATH,
                jwtSecret = env("JWT_SECRET") ?: DEFAULT_DEV_JWT_SECRET,
                tokenExpirationMinutes = tokenExpiration,
                logLevel = env("LOG_LEVEL") ?: DEFAULT_LOG_LEVEL,
            )
        }

        private const val DEFAULT_HOST = "0.0.0.0"
        private const val DEFAULT_PORT = 8080
        private const val DEFAULT_DATABASE_PATH = "./data/tabhost.db"
        private const val DEFAULT_BACKUP_PATH = "./backups"
        private const val DEFAULT_TOKEN_EXPIRATION_MINUTES = 15L
        private const val DEFAULT_LOG_LEVEL = "INFO"

        // Placeholder only: every non-local deployment MUST set JWT_SECRET explicitly.
        // Authentication (phase 2) will refuse to start if this default is still active
        // outside a development environment.
        const val DEFAULT_DEV_JWT_SECRET = "dev-insecure-secret-change-me"
    }
}
