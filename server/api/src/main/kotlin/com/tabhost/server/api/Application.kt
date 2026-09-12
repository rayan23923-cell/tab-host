package com.tabhost.server.api

import com.tabhost.server.api.plugins.configureErrorHandling
import com.tabhost.server.api.plugins.configureSerialization
import com.tabhost.server.api.routes.apiV1Routes
import com.tabhost.server.api.routes.authRoutes
import com.tabhost.server.api.routes.healthRoutes
import com.tabhost.server.api.routes.roleRoutes
import com.tabhost.server.api.routes.userRoutes
import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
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
import io.ktor.server.application.Application
import io.ktor.server.cio.CIO
import io.ktor.server.cio.CIOApplicationEngine
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import java.util.concurrent.CountDownLatch
import javax.sql.DataSource
import kotlinx.coroutines.runBlocking
import org.jetbrains.exposed.v1.jdbc.Database
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("Application")

/**
 * Plain JVM entry point: runs the server as a standalone process (Mini PC, Linux, a VPS).
 * A future Android host does NOT call this `main` — it links this module as a library
 * and calls [startServer] directly from inside its own foreground service instead, so the
 * engine never depends on anything Android-specific.
 */
fun main() {
    val config = AppConfig.load()
    val engine = startServer(config)

    // Ktor's CIO engine runs its workers on daemon threads, so the JVM would otherwise exit
    // the instant main() returns. Block the main thread until a shutdown signal arrives.
    val shutdownLatch = CountDownLatch(1)
    Runtime.getRuntime().addShutdownHook(
        Thread {
            engine.stop(1000, 2000)
            shutdownLatch.countDown()
        },
    )
    shutdownLatch.await()
}

/** Builds the database, runs pending migrations, and starts the Ktor engine (non-blocking). */
fun startServer(config: AppConfig): EmbeddedServer<CIOApplicationEngine, CIOApplicationEngine.Configuration> {
    logger.info("Starting tab-host server on {}:{}", config.serverHost, config.serverPort)
    validateProductionSafety(config)

    val dataSource = DataSourceFactory.create(config)
    MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all())

    val database = DatabaseFactory.connect(dataSource)
    val users = ExposedUserRepository(database)
    val rbac = ExposedRbacRepository(database)
    runBlocking { AdminBootstrap.ensureAdminExists(users, rbac, config.adminBootstrapPassword) }

    val engine = embeddedServer(CIO, host = config.serverHost, port = config.serverPort) {
        module(dataSource, database, config, users, rbac)
    }
    engine.start(wait = false)
    return engine
}

/** Fails fast rather than serving traffic with defaults nobody meant to keep. */
private fun validateProductionSafety(config: AppConfig) {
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

    configureSerialization()
    configureErrorHandling()
    routing {
        healthRoutes(dataSource)
        apiV1Routes()
        authRoutes(authService)
        userRoutes(users, rbac, jwtService)
        roleRoutes(rbac, jwtService)
    }
}
