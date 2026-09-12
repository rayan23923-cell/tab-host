package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.PingResponse
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.route

/**
 * Empty versioned scaffold: every future feature route (`/api/v1/auth`, `/api/v1/patients`, ...)
 * nests inside this `route("/api/v1") { }` block. A future `/api/v2` is a second, independent
 * `route("/api/v2") { }` registered alongside this one — v1 clients are never affected by it.
 */
fun Route.apiV1Routes() {
    route("/api/v1") {
        get("/ping") {
            call.respond(PingResponse())
        }
    }
}
