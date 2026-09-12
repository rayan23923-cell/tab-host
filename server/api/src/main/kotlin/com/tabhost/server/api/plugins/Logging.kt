package com.tabhost.server.api.plugins

import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.plugins.calllogging.CallLogging
import io.ktor.server.request.httpMethod
import io.ktor.server.request.path
import org.slf4j.event.Level

/**
 * Logs one line per request (method, path, status, timing) — never headers or the request
 * body, so an `Authorization: Bearer ...` header or a login password never reaches a log file.
 */
fun Application.configureCallLogging() {
    install(CallLogging) {
        level = Level.INFO
        format { call ->
            val status = call.response.status()?.value ?: "-"
            "${call.request.httpMethod.value} ${call.request.path()} -> $status"
        }
    }
}
