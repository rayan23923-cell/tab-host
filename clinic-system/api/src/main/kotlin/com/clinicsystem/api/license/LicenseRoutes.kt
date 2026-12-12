package com.clinicsystem.api.license

import com.clinicsystem.api.dto.ApiError
import com.clinicsystem.api.dto.ErrorResponse
import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserRole
import io.ktor.http.HttpMethod
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.Application
import io.ktor.server.application.ApplicationCall
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.request.httpMethod
import io.ktor.server.request.path
import io.ktor.server.request.receiveText
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("License")

/** Paths the apps need even when the server is stopped: sign in, and see or fix the licence. */
private fun alwaysAllowed(path: String): Boolean =
    path == "/api/v1/ping" ||
        path.startsWith("/api/v1/auth/") ||
        path == "/api/v1/license" || path.startsWith("/api/v1/license/")

private fun isReadOnly(method: HttpMethod) = method == HttpMethod.Get || method == HttpMethod.Head || method == HttpMethod.Options

/**
 * Applies the licence to the apps' API (`/api/v1`). The health check, the `/server-admin` page and the browser
 * version of the app stay reachable, so the licence can always be seen and fixed.
 *
 * - Trial ended without activation: reading works (and printing what is there), changes are refused with
 *   `LICENSE_REQUIRED`.
 * - Stopped in the licensing portal: everything but signing in and the licence is refused with `SERVER_STOPPED`.
 */
fun Application.configureLicenseEnforcement(license: LicenseManager) {
    intercept(ApplicationCallPipeline.Plugins) {
        val path = call.request.path()
        if (!path.startsWith("/api/v1/") || alwaysAllowed(path)) return@intercept
        val state = license.state()
        val refusal = when (state) {
            LicenseState.TRIAL, LicenseState.ACTIVE -> null
            LicenseState.STOPPED -> ApiError(
                code = "SERVER_STOPPED",
                message = "السيرفر موقوف من إدارة التراخيص. راجع إدارة النظام لإعادة تشغيله.",
            )
            LicenseState.EXPIRED ->
                if (isReadOnly(call.request.httpMethod) || path.startsWith("/api/v1/print")) null
                else ApiError(
                    code = "LICENSE_REQUIRED",
                    message = "انتهت الفترة التجريبية. يمكن عرض البيانات فقط حتى يُفعَّل السيرفر برمز تفعيل.",
                )
        }
        if (refusal != null) {
            call.respond(HttpStatusCode.Forbidden, ErrorResponse(error = refusal))
            finish()
        }
    }

    // Check in with the licensing portal now and then (nothing happens before activation).
    launch {
        while (isActive) {
            runCatching { withContext(Dispatchers.IO) { license.checkIn() } }
                .onFailure { logger.warn("Licence check-in failed: {}", it.message) }
            delay(license.nextCheckDelayMs())
        }
    }
}

private suspend fun ApplicationCall.requireLicenseAdmin(jwtService: JwtService, clinicUsers: ClinicUserRepository): ClinicUser {
    val principal = authenticate(jwtService)
    val user = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!user.isActive) throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    if (!user.isSuperAdmin && user.defaultRole != UserRole.ADMIN) {
        throw AppException.Forbidden(message = "تفعيل السيرفر لمدير النظام فقط.")
    }
    return user
}

/** Runs an activation and turns its failure into the API's error envelope. */
internal fun LicenseManager.activateOrThrow(code: String): LicenseStatus = try {
    activate(code)
} catch (e: LicenseActivationException) {
    if (e.unreachable) throw AppException.Unavailable(e.code, e.message)
    throw AppException.Validation(e.code, e.message)
}

/**
 * - `GET /api/v1/license`: the licence status (open, so the apps can show it before and after sign-in).
 * - `POST /api/v1/license/activate` `{code}`: activate with a code from the licensing portal (an admin).
 * - `POST /api/v1/license/check`: check with the portal now, e.g. right after starting the code again there.
 */
fun Route.licenseRoutes(license: LicenseManager, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/license") {
        get {
            call.respond(license.status())
        }
        post("/activate") {
            call.requireLicenseAdmin(jwtService, clinicUsers)
            val code = runCatching {
                Json.parseToJsonElement(call.receiveText()).jsonObject["code"]?.jsonPrimitive?.contentOrNull
            }.getOrNull()?.trim().orEmpty()
            if (code.isEmpty()) throw AppException.Validation("VALIDATION_ERROR", "اكتب رمز التفعيل.")
            val status = withContext(Dispatchers.IO) { license.activateOrThrow(code) }
            call.respond(status)
        }
        post("/check") {
            call.requireLicenseAdmin(jwtService, clinicUsers)
            withContext(Dispatchers.IO) { license.checkIn() }
            call.respond(license.status())
        }
    }
}
