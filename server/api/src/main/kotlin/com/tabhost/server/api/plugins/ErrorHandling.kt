package com.tabhost.server.api.plugins

import com.tabhost.server.api.dto.ApiError
import com.tabhost.server.api.dto.ErrorResponse
import com.tabhost.server.core.error.AppException
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.plugins.statuspages.StatusPages
import io.ktor.server.request.path
import io.ktor.server.response.respond
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("ErrorHandling")

/**
 * Every error response, expected or not, comes out as
 * `{ "success": false, "error": { "code": ..., "message": ... } }` — never a raw
 * stack trace. [AppException] carries an intentional code/status; anything else is
 * logged in full server-side and reported to the caller as a generic 500.
 */
fun Application.configureErrorHandling() {
    install(StatusPages) {
        exception<AppException> { call, cause ->
            call.respond(
                HttpStatusCode.fromValue(cause.httpStatusCode),
                ErrorResponse(error = ApiError(code = cause.code, message = cause.message)),
            )
        }
        exception<Throwable> { call, cause ->
            logger.error("Unhandled exception on {}", call.request.path(), cause)
            call.respond(
                HttpStatusCode.InternalServerError,
                ErrorResponse(error = ApiError(code = "INTERNAL_ERROR", message = "Internal server error")),
            )
        }
        status(HttpStatusCode.NotFound) { call, status ->
            call.respond(
                status,
                ErrorResponse(error = ApiError(code = "NOT_FOUND", message = "Resource not found")),
            )
        }
    }
}
