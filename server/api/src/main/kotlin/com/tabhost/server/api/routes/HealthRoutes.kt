package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.HealthResponse
import com.tabhost.server.api.dto.HealthStatus
import com.tabhost.server.database.DatabaseHealth
import io.ktor.http.HttpStatusCode
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import javax.sql.DataSource

fun Route.healthRoutes(dataSource: DataSource) {
    get("/health") {
        val databaseUp = DatabaseHealth.isUp(dataSource)
        val response = HealthResponse(
            server = HealthStatus.UP,
            database = if (databaseUp) HealthStatus.UP else HealthStatus.DOWN,
        )
        val statusCode = if (databaseUp) HttpStatusCode.OK else HttpStatusCode.ServiceUnavailable
        call.respond(statusCode, response)
    }
}
