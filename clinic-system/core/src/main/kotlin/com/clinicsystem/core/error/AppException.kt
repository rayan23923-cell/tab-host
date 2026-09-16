package com.clinicsystem.core.error

/**
 * Base of every business/application error the server raises deliberately.
 *
 * The API layer's StatusPages plugin catches this hierarchy and turns it into the unified
 * `{ success: false, error: { code, message } }` envelope, using [httpStatusCode] for the
 * response status — callers never see a raw stack trace or an ad-hoc error shape.
 *
 * [code] is a stable, machine-readable identifier (e.g. "PATIENT_NOT_FOUND") that client
 * apps can branch on; it must never change once shipped.
 */
sealed class AppException(
    val code: String,
    override val message: String,
    val httpStatusCode: Int,
) : RuntimeException(message) {

    class NotFound(code: String, message: String) : AppException(code, message, 404)

    class Validation(code: String, message: String) : AppException(code, message, 400)

    class Conflict(code: String, message: String) : AppException(code, message, 409)

    class Unauthorized(code: String = "UNAUTHORIZED", message: String = "Authentication is required") :
        AppException(code, message, 401)

    class Forbidden(code: String = "FORBIDDEN", message: String = "You do not have permission to do this") :
        AppException(code, message, 403)

    class PayloadTooLarge(code: String = "PAYLOAD_TOO_LARGE", message: String = "Request body is too large") :
        AppException(code, message, 413)

    class TooManyRequests(code: String = "TOO_MANY_REQUESTS", message: String = "Too many requests, please slow down") :
        AppException(code, message, 429)

    /** A real feature the caller is otherwise allowed to use, but that isn't usable right now —
     * e.g. an AI-assisted endpoint when the server operator hasn't turned AI on (see
     * `com.clinicsystem.ai.AiService`). Distinct from [Forbidden] (which means "you specifically
     * may never do this"): here the same request would succeed once the feature is available. */
    class Unavailable(code: String, message: String) : AppException(code, message, 503)

    class Internal(code: String = "INTERNAL_ERROR", message: String = "Internal server error") :
        AppException(code, message, 500)
}
