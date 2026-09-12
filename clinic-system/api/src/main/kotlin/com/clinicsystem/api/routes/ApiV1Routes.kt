package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PingResponse
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.route

fun Route.apiV1Routes() {
    route("/api/v1") {
        get("/ping") {
            call.respond(PingResponse())
        }
    }
}
