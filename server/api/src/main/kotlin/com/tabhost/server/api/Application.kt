package com.tabhost.server.api

import com.tabhost.server.api.plugins.configureErrorHandling
import com.tabhost.server.api.plugins.configureSerialization
import com.tabhost.server.api.routes.apiV1Routes
import com.tabhost.server.api.routes.healthRoutes
import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.migration.MigrationRunner
import com.tabhost.server.database.migration.Migrations
import io.ktor.server.application.Application
import io.ktor.server.cio.CIO
import io.ktor.server.cio.CIOApplicationEngine
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import java.util.concurrent.CountDownLatch
import javax.sql.DataSource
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

    val dataSource = DataSourceFactory.create(config)
    MigrationRunner(dataSource).migrate(Migrations.all())

    val engine = embeddedServer(CIO, host = config.serverHost, port = config.serverPort) {
        module(dataSource)
    }
    engine.start(wait = false)
    return engine
}

fun Application.module(dataSource: DataSource) {
    configureSerialization()
    configureErrorHandling()
    routing {
        healthRoutes(dataSource)
        apiV1Routes()
    }
}
