package com.clinicsystem.core.config

import java.time.ZoneId

/**
 * Server configuration, resolved once at startup from environment variables.
 *
 * Every setting has a safe local-development default so the server can start with zero
 * configuration, but any deployment with `ENVIRONMENT` set to something other than
 * `development` is expected to override the security-sensitive ones — see
 * [com.clinicsystem.core.config.AppConfig.isProduction] and its startup check in `:api`.
 */
data class AppConfig(
    val environment: String,
    val serverName: String,
    val serverHost: String,
    val serverPort: Int,
    val timezone: String,
    val databasePath: String,
    /**
     * JDBC driver class for [databasePath]. Defaults to `org.xerial:sqlite-jdbc`'s driver,
     * which ships native binaries for desktop OSes only — it does not load on Android's ART
     * runtime. A host embedding this server inside an Android process (see `clinic-host/`)
     * must override this to an Android-compatible SQLite JDBC driver instead.
     */
    val jdbcDriverClassName: String,
    /**
     * When false, [com.clinicsystem.database.DataSourceFactory] hands out a single directly-
     * instantiated JDBC connection instead of pooling through HikariCP. Exists for JDBC drivers
     * that only implement a subset of `java.sql.Connection` (e.g. one bridging Android's native
     * SQLite, whose runtime `java.sql.Connection` interface itself omits JDBC 4.1 additions like
     * `getNetworkTimeout()`): HikariCP's own connection setup calls such optional methods
     * unconditionally and does not catch the resulting `NoSuchMethodError` — confirmed on a real
     * device, not assumed — so pooling such a driver through Hikari fails every time before a
     * single connection is ever handed out. `:database` already runs SQLite with a
     * `maximumPoolSize` of 1 regardless, so a real pool buys nothing here anyway.
     */
    val useConnectionPool: Boolean,
    val jwtSecret: String,
    val tokenExpirationMinutes: Long,
    val refreshTokenValidityDays: Long,
    val adminBootstrapEmail: String,
    val adminBootstrapPassword: String,
    val logLevel: String,
    val logRetentionDays: Int,
    val authRateLimitPerMinute: Int,
    val maxRequestBodyBytes: Long,
    /** Where uploaded files (patient photos/radiographs, ...) are written on disk — a plain
     * directory alongside [databasePath], not object storage; see `PatientFileStorage`. */
    val uploadsPath: String,
    /** A separate, larger limit than [maxRequestBodyBytes] for multipart file-upload requests
     * specifically — see `configureRequestLimits`. */
    val maxUploadBytes: Long,
    /**
     * Master switch for every AI-assisted feature (clinical-note extraction, patient lookup,
     * ...) — see `:ai`. Off by default: a clinic's server operator opts in explicitly once an
     * [anthropicApiKey] is provisioned, the same "safe until configured" posture as every other
     * secret-gated setting here. Independent of [com.clinicsystem.identity.user.ClinicUser]'s own
     * per-role AI permission — this is the whole-server kill switch; the permission decides which
     * roles can use it once the server allows it at all.
     */
    val aiEnabled: Boolean,
    /** Never logged, never returned by any endpoint — see `AiRoutes.kt`'s status response, which
     * reports only whether AI is usable, not this value. Null (the default) means AI can't
     * actually run even if [aiEnabled] is true; see [com.clinicsystem.ai.AiService.isAvailable]. */
    val anthropicApiKey: String?,
    /** Model id used for every AI-assisted call — see the Claude API model table for current
     * ids. Deliberately overridable (not hardcoded) so a deployment can trade cost for capability
     * without a code change. */
    val aiModel: String,
    /**
     * Demo/offline stand-in for [anthropicApiKey]: when true (and [aiEnabled] is also true),
     * [com.clinicsystem.ai.AiService] answers every AI request with a clearly-labeled fake
     * response instead of calling Anthropic — lets a deployment try the AI-assisted UI end to
     * end before it has provisioned a real key. Takes priority over [anthropicApiKey] when both
     * are set, since flipping this on is an explicit "use fake data" choice.
     */
    val aiMockMode: Boolean,
    /**
     * Folder holding a `flutter build web` output of clinic-app to serve at `/`, so any browser
     * on the clinic network can open the system at this server's address. Null (the default)
     * still serves a web build bundled inside the server itself (classpath `webui/`), if one was
     * packaged in; see `:api`'s WebUi.kt. Setting this lets a deployment swap the web build
     * without rebuilding the server.
     */
    val webUiPath: String? = null,
    /**
     * HTTPS inside the clinic under a fixed name, see `:api`'s `https/LocalHttps.kt`. Off unless both
     * [duckDnsDomain] and [duckDnsToken] are set: then the server keeps `<domain>.duckdns.org` pointed at its
     * own LAN address, gets a Let's Encrypt certificate for it through a DNS-01 challenge (DuckDNS TXT record),
     * renews it, and serves HTTPS on [httpsPort] in front of the plain HTTP port.
     */
    val httpsPort: Int = DEFAULT_HTTPS_PORT,
    /** The DuckDNS sub-domain alone (`azoclinic-local`), or the full name; `.duckdns.org` is assumed. */
    val duckDnsDomain: String? = null,
    /** The DuckDNS account token. Never logged, never returned by an endpoint. */
    val duckDnsToken: String? = null,
    /** Where the ACME account key, the certificate and its key are kept. Defaults next to the database. */
    val tlsDir: String? = null,
    /** ACME directory; Let's Encrypt production unless overridden (staging / a test CA). */
    val acmeDirectoryUrl: String = DEFAULT_ACME_DIRECTORY_URL,
    /**
     * HTTPS with no internet at all: the server makes its own certificate authority (installed once on each
     * device from `/https-setup`), signs a certificate for [localHostName]`.local` and its current LAN addresses,
     * and announces that name on the network over mDNS. Used when no DuckDNS name is configured.
     */
    val localHttpsEnabled: Boolean = false,
    /** The mDNS name without `.local`. */
    val localHostName: String = DEFAULT_LOCAL_HOSTNAME,
) {
    val duckDnsHttpsEnabled: Boolean get() = !duckDnsDomain.isNullOrBlank() && !duckDnsToken.isNullOrBlank()
    val httpsEnabled: Boolean get() = duckDnsHttpsEnabled || localHttpsEnabled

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

            val maxUploadBytes = env("MAX_UPLOAD_BYTES")?.toLongOrNull() ?: DEFAULT_MAX_UPLOAD_BYTES
            require(maxUploadBytes > 0) { "MAX_UPLOAD_BYTES must be positive, was $maxUploadBytes" }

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
                jdbcDriverClassName = env("JDBC_DRIVER_CLASS_NAME") ?: DEFAULT_JDBC_DRIVER_CLASS_NAME,
                useConnectionPool = env("JDBC_USE_CONNECTION_POOL")?.toBooleanStrictOrNull() ?: true,
                jwtSecret = env("JWT_SECRET") ?: DEFAULT_DEV_JWT_SECRET,
                tokenExpirationMinutes = tokenExpiration,
                refreshTokenValidityDays = refreshTokenDays,
                adminBootstrapEmail = env("ADMIN_BOOTSTRAP_EMAIL") ?: DEFAULT_ADMIN_BOOTSTRAP_EMAIL,
                adminBootstrapPassword = env("ADMIN_BOOTSTRAP_PASSWORD") ?: DEFAULT_DEV_ADMIN_PASSWORD,
                logLevel = env("LOG_LEVEL") ?: DEFAULT_LOG_LEVEL,
                logRetentionDays = logRetention,
                authRateLimitPerMinute = authRateLimit,
                maxRequestBodyBytes = maxBodyBytes,
                uploadsPath = env("UPLOADS_PATH") ?: DEFAULT_UPLOADS_PATH,
                maxUploadBytes = maxUploadBytes,
                aiEnabled = env("AI_ENABLED")?.toBooleanStrictOrNull() ?: false,
                anthropicApiKey = env("ANTHROPIC_API_KEY")?.takeIf { it.isNotBlank() },
                aiModel = env("AI_MODEL") ?: DEFAULT_AI_MODEL,
                aiMockMode = env("AI_MOCK_MODE")?.toBooleanStrictOrNull() ?: false,
                webUiPath = env("WEB_UI_PATH")?.takeIf { it.isNotBlank() },
                httpsPort = env("HTTPS_PORT")?.toIntOrNull()?.also {
                    require(it in 1..65535) { "HTTPS_PORT must be between 1 and 65535, was $it" }
                } ?: DEFAULT_HTTPS_PORT,
                duckDnsDomain = env("DUCKDNS_DOMAIN")?.trim()?.takeIf { it.isNotBlank() },
                duckDnsToken = env("DUCKDNS_TOKEN")?.trim()?.takeIf { it.isNotBlank() },
                tlsDir = env("TLS_DIR")?.takeIf { it.isNotBlank() },
                acmeDirectoryUrl = env("ACME_DIRECTORY_URL")?.takeIf { it.isNotBlank() } ?: DEFAULT_ACME_DIRECTORY_URL,
                localHttpsEnabled = env("LOCAL_HTTPS")?.toBooleanStrictOrNull() ?: false,
                localHostName = env("LOCAL_HOSTNAME")?.trim()?.lowercase()?.removeSuffix(".local")
                    ?.takeIf { it.matches(Regex("[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?")) } ?: DEFAULT_LOCAL_HOSTNAME,
            )
        }

        private const val DEFAULT_ENVIRONMENT = "development"
        private const val DEFAULT_SERVER_NAME = "Clinic System Server"
        private const val DEFAULT_HOST = "0.0.0.0"
        private const val DEFAULT_PORT = 8080
        private const val DEFAULT_TIMEZONE = "Asia/Baghdad"
        private const val DEFAULT_DATABASE_PATH = "./data/clinicsystem.db"
        private const val DEFAULT_JDBC_DRIVER_CLASS_NAME = "org.sqlite.JDBC"
        private const val DEFAULT_TOKEN_EXPIRATION_MINUTES = 15L
        private const val DEFAULT_REFRESH_TOKEN_DAYS = 30L
        private const val DEFAULT_ADMIN_BOOTSTRAP_EMAIL = "admin@clinic.local"
        private const val DEFAULT_LOG_LEVEL = "INFO"
        private const val DEFAULT_LOG_RETENTION_DAYS = 14
        private const val DEFAULT_AUTH_RATE_LIMIT_PER_MINUTE = 10
        private const val DEFAULT_MAX_REQUEST_BODY_BYTES = 1_048_576L // 1 MiB
        private const val DEFAULT_UPLOADS_PATH = "./data/uploads"
        // 64 MiB: an intraoral-scanner STL is typically 20-80 MB (the old 15 MiB fit photos and radiographs
        // but rejected every scan). The upload route reads a file fully into memory, so keep this bounded.
        private const val DEFAULT_MAX_UPLOAD_BYTES = 67_108_864L // 64 MiB
        const val DEFAULT_HTTPS_PORT = 8443
        const val DEFAULT_LOCAL_HOSTNAME = "azo-clinic"
        const val DEFAULT_ACME_DIRECTORY_URL = "https://acme-v02.api.letsencrypt.org/directory"
        private const val DEFAULT_AI_MODEL = "claude-opus-5"

        // Placeholders only: every non-development deployment (ENVIRONMENT != "development")
        // MUST set these explicitly — see AppConfig.isProduction and its startup check in :api.
        const val DEFAULT_DEV_JWT_SECRET = "dev-insecure-secret-change-me"
        const val DEFAULT_DEV_ADMIN_PASSWORD = "admin-change-me"
    }
}
