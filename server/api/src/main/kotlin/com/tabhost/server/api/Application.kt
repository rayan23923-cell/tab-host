package com.tabhost.server.api

import com.tabhost.server.api.plugins.AUTH_RATE_LIMIT
import com.tabhost.server.api.plugins.configureCallLogging
import com.tabhost.server.api.plugins.configureErrorHandling
import com.tabhost.server.api.plugins.configureRateLimiting
import com.tabhost.server.api.plugins.configureRequestLimits
import com.tabhost.server.api.plugins.configureSerialization
import com.tabhost.server.api.routes.apiV1Routes
import com.tabhost.server.api.routes.authRoutes
import com.tabhost.server.api.routes.healthRoutes
import com.tabhost.server.api.routes.healthSafetyRoutes
import com.tabhost.server.api.routes.patientRoutes
import com.tabhost.server.api.routes.roleRoutes
import com.tabhost.server.api.routes.userRoutes
import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
import com.tabhost.server.database.audit.ExposedAuditLogRepository
import com.tabhost.server.database.migration.DatabaseMigrations
import com.tabhost.server.database.migration.MigrationRunner
import com.tabhost.server.identity.IdentityMigrations
import com.tabhost.server.identity.auth.AdminBootstrap
import com.tabhost.server.identity.auth.AuthService
import com.tabhost.server.identity.auth.ExposedRefreshTokenRepository
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.device.ExposedDeviceRepository
import com.tabhost.server.identity.rbac.ExposedRbacRepository
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.identity.user.ExposedUserRepository
import com.tabhost.server.identity.user.UserRepository
import com.tabhost.server.patients.HealthSafetyService
import com.tabhost.server.patients.PatientMigrations
import com.tabhost.server.patients.PatientService
import com.tabhost.server.patients.contact.ExposedPatientContactRepository
import com.tabhost.server.patients.document.DocumentStorage
import com.tabhost.server.patients.document.ExposedPatientDocumentRepository
import com.tabhost.server.patients.medical.ExposedAllergyRepository
import com.tabhost.server.patients.medical.ExposedMedicalHistoryRepository
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.safety.ExposedHealthSafetyCheckRepository
import io.ktor.server.application.Application
import io.ktor.server.cio.CIO
import io.ktor.server.cio.CIOApplicationEngine
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.plugins.ratelimit.rateLimit
import io.ktor.server.routing.routing
import java.util.concurrent.CountDownLatch
import javax.sql.DataSource
import kotlinx.coroutines.runBlocking
import org.jetbrains.exposed.v1.jdbc.Database
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("Application")

/** Everything a caller needs to shut the running server down cleanly. */
class ServerHandle internal constructor(
    private val engine: EmbeddedServer<CIOApplicationEngine, CIOApplicationEngine.Configuration>,
    private val dataSource: DataSource,
) {
    fun stop() {
        engine.stop(1000, 2000)
        // Important now that WAL mode is on: a clean connection close lets SQLite checkpoint
        // the -wal file back into the main database file instead of leaving that for next boot.
        (dataSource as? AutoCloseable)?.close()
    }
}

/**
 * Plain JVM entry point: runs the server as a standalone process (Mini PC, Linux, a VPS).
 * A future Android host does NOT call this `main` — it links this module as a library
 * and calls [startServer] directly from inside its own foreground service instead, so the
 * engine never depends on anything Android-specific.
 */
fun main() {
    val config = AppConfig.load()
    val handle = startServer(config)

    // Ktor's CIO engine runs its workers on daemon threads, so the JVM would otherwise exit
    // the instant main() returns. Block the main thread until a shutdown signal arrives.
    val shutdownLatch = CountDownLatch(1)
    Runtime.getRuntime().addShutdownHook(
        Thread {
            logger.info("Shutdown signal received, stopping gracefully")
            handle.stop()
            logger.info("SERVER STOPPED")
            shutdownLatch.countDown()
        },
    )
    shutdownLatch.await()
}

/** Builds the database, runs pending migrations, and starts the Ktor engine (non-blocking). */
fun startServer(config: AppConfig): ServerHandle {
    logger.info("Starting {} on {}:{}", config.serverName, config.serverHost, config.serverPort)
    validateProductionSafety(config)

    // 1. Database check + 2. Migration check (daily startup checklist, steps 1-2)
    val dataSource = DataSourceFactory.create(config)
    MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all())
    logger.info("DATABASE_CONNECTED")

    val database = DatabaseFactory.connect(dataSource)
    val users = ExposedUserRepository(database)
    val rbac = ExposedRbacRepository(database)
    runBlocking { AdminBootstrap.ensureAdminExists(users, rbac, config.adminBootstrapPassword) }

    val engine = embeddedServer(CIO, host = config.serverHost, port = config.serverPort) {
        module(dataSource, database, config, users, rbac)
    }
    engine.start(wait = false)
    logger.info("SERVER_STARTED")
    return ServerHandle(engine, dataSource)
}

/** Fails fast rather than serving traffic with defaults nobody meant to keep. */
internal fun validateProductionSafety(config: AppConfig) {
    if (!config.isProduction) return

    val insecureDefaults = buildList {
        if (config.jwtSecret == AppConfig.DEFAULT_DEV_JWT_SECRET) add("JWT_SECRET")
        if (config.adminBootstrapPassword == AppConfig.DEFAULT_DEV_ADMIN_PASSWORD) add("ADMIN_BOOTSTRAP_PASSWORD")
    }
    check(insecureDefaults.isEmpty()) {
        "Refusing to start with ENVIRONMENT=${config.environment}: " +
            "${insecureDefaults.joinToString()} must be set explicitly outside development."
    }
}

fun Application.module(
    dataSource: DataSource,
    database: Database,
    config: AppConfig,
    users: UserRepository,
    rbac: RbacRepository,
) {
    val devices = ExposedDeviceRepository(database)
    val refreshTokens = ExposedRefreshTokenRepository(database)
    val jwtService = JwtService(config.jwtSecret)
    val authService = AuthService(users, rbac, devices, refreshTokens, jwtService, config)

    val auditLog = ExposedAuditLogRepository(database)
    val patientService = PatientService(
        patients = ExposedPatientRepository(database),
        contacts = ExposedPatientContactRepository(database),
        medicalHistory = ExposedMedicalHistoryRepository(database),
        allergies = ExposedAllergyRepository(database),
        documents = ExposedPatientDocumentRepository(database),
        documentStorage = DocumentStorage(config.documentsPath),
        auditLog = auditLog,
    )
    val healthSafetyService = HealthSafetyService(
        patients = ExposedPatientRepository(database),
        checks = ExposedHealthSafetyCheckRepository(database),
        auditLog = auditLog,
    )

    configureSerialization()
    configureErrorHandling()
    configureCallLogging()
    configureRequestLimits(config.maxRequestBodyBytes)
    configureRateLimiting(config.authRateLimitPerMinute)

    routing {
        healthRoutes(dataSource, config)
        apiV1Routes()
        rateLimit(AUTH_RATE_LIMIT) {
            authRoutes(authService)
        }
        userRoutes(users, rbac, jwtService)
        roleRoutes(rbac, jwtService)
        patientRoutes(patientService, rbac, jwtService)
        healthSafetyRoutes(healthSafetyService, rbac, jwtService)
    }
}
