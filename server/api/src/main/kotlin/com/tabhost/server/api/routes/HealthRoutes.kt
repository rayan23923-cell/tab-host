package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.HealthResponse
import com.tabhost.server.api.dto.HealthStatus
import com.tabhost.server.api.dto.StorageInfo
import com.tabhost.server.api.dto.StorageLevel
import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DatabaseHealth
import com.tabhost.server.database.StorageHealth
import io.ktor.http.HttpStatusCode
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import java.io.File
import javax.sql.DataSource

fun Route.healthRoutes(dataSource: DataSource, config: AppConfig) {
    get("/health") {
        val databaseUp = DatabaseHealth.isUp(dataSource)
        val storageRoot = File(config.databasePath).absoluteFile.parentFile ?: File(".")
        val storage = StorageHealth.check(storageRoot)

        val response = HealthResponse(
            server = HealthStatus.UP,
            database = if (databaseUp) HealthStatus.UP else HealthStatus.DOWN,
            storage = StorageInfo(
                level = storage.level.toDto(),
                usedPercent = storage.usedPercent,
                freeBytes = storage.freeBytes,
                totalBytes = storage.totalBytes,
            ),
        )

        // Storage being low doesn't make the server non-functional by itself, but it should
        // never be reported as a silent 200 — a monitoring script polling this endpoint must
        // be able to tell "everything is fine" from "about to run out of disk" without parsing
        // the body.
        val statusCode = when {
            !databaseUp -> HttpStatusCode.ServiceUnavailable
            storage.level == StorageHealth.Level.CRITICAL -> HttpStatusCode.ServiceUnavailable
            else -> HttpStatusCode.OK
        }
        call.respond(statusCode, response)
    }
}

private fun StorageHealth.Level.toDto(): StorageLevel = when (this) {
    StorageHealth.Level.OK -> StorageLevel.OK
    StorageHealth.Level.WARNING -> StorageLevel.WARNING
    StorageHealth.Level.CRITICAL_WARNING -> StorageLevel.CRITICAL_WARNING
    StorageHealth.Level.CRITICAL -> StorageLevel.CRITICAL
}
