package com.tabhost.server.api.plugins

import com.tabhost.server.api.dto.ApiError
import com.tabhost.server.api.dto.ErrorResponse
import com.tabhost.server.core.error.AppException
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.Application
import io.ktor.server.application.install
import io.ktor.server.plugins.BadRequestException
import io.ktor.server.plugins.statuspages.StatusPages
import io.ktor.server.request.path
import io.ktor.server.response.respond
import java.sql.SQLTransientConnectionException
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("ErrorHandling")

/**
 * Every error response, expected or not, comes out as
 * `{ "success": false, "error": { "code": ..., "message": ... } }` — never a raw
 * stack trace. [AppException] carries an intentional code/status; a few well-known
 * framework exceptions get a specific, honest status instead of falling through to a
 * generic 500; anything else is logged in full server-side and reported as a generic 500.
 */
fun Application.configureErrorHandling() {
    install(StatusPages) {
        exception<AppException> { call, cause ->
            call.respond(
                HttpStatusCode.fromValue(cause.httpStatusCode),
                ErrorResponse(error = ApiError(code = cause.code, message = cause.message)),
            )
        }
        exception<BadRequestException> { call, cause ->
            // Malformed/unparsable JSON body, wrong content type, etc. — the caller's fault,
            // not ours; the underlying parser exception is logged, never shown to the caller.
            logger.warn("Malformed request body on {}: {}", call.request.path(), cause.message)
            call.respond(
                HttpStatusCode.BadRequest,
                ErrorResponse(error = ApiError(code = "INVALID_REQUEST_BODY", message = "Request body could not be parsed")),
            )
        }
        exception<SQLTransientConnectionException> { call, cause ->
            // HikariCP timed out waiting for the single pooled SQLite connection to free up.
            // A bounded, honest "try again" beats hanging the caller or a generic 500.
            logger.warn("Database connection pool exhausted on {}", call.request.path(), cause)
            call.respond(
                HttpStatusCode.ServiceUnavailable,
                ErrorResponse(error = ApiError(code = "DATABASE_BUSY", message = "The server is busy, please retry")),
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
