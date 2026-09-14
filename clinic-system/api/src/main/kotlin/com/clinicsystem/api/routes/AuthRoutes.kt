package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.AuthenticatedUserResponse
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.LogoutRequest
import com.clinicsystem.api.dto.RefreshRequest
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.identity.auth.AuthService
import com.clinicsystem.identity.auth.LoginResult
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.post
import io.ktor.server.routing.route

fun Route.authRoutes(authService: AuthService) {
    route("/api/v1/auth") {
        post("/login") {
            val request = call.receive<LoginRequest>()
            val result = authService.login(request.email, request.password)
            call.respond(HttpStatusCode.OK, result.toResponse())
        }

        post("/refresh") {
            val request = call.receive<RefreshRequest>()
            val result = authService.refresh(request.refreshToken)
            call.respond(HttpStatusCode.OK, result.toResponse())
        }

        post("/logout") {
            val request = call.receive<LogoutRequest>()
            authService.logout(request.refreshToken)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

/**
 * [profileImage] on [LoginResult] is the raw stored path (identity is framework-agnostic and
 * doesn't know about API URL shapes) — turn it into the same `/api/v1/...` URL clients fetch it
 * from, matching [com.clinicsystem.api.routes.toResponse] on [com.clinicsystem.identity.user.ClinicUser].
 */
private fun LoginResult.toResponse() = TokenResponse(
    accessToken = accessToken,
    accessTokenExpiresAt = accessTokenExpiresAt,
    refreshToken = refreshToken,
    refreshTokenExpiresAt = refreshTokenExpiresAt,
    user = AuthenticatedUserResponse(
        id = userId,
        clinicId = clinicId,
        username = username,
        email = email,
        defaultRole = defaultRole.name,
        permissions = permissions,
        isSuperAdmin = isSuperAdmin,
        profileImage = if (profileImage != null) "/api/v1/clinics/$clinicId/users/$userId/profile-image" else null,
    ),
)
