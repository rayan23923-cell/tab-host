package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.AuthenticatedUserResponse
import com.tabhost.server.api.dto.LoginRequest
import com.tabhost.server.api.dto.LogoutRequest
import com.tabhost.server.api.dto.RefreshRequest
import com.tabhost.server.api.dto.TokenResponse
import com.tabhost.server.core.error.AppException
import com.tabhost.server.identity.auth.AuthService
import com.tabhost.server.identity.auth.DeviceRegistration
import com.tabhost.server.identity.auth.LoginResult
import com.tabhost.server.identity.device.DeviceType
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
            val deviceType = parseDeviceType(request.deviceType)
            val result = authService.login(
                request.username,
                request.password,
                DeviceRegistration(deviceType, request.deviceName, request.appVersion, request.osVersion),
            )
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

private fun parseDeviceType(value: String): DeviceType =
    runCatching { DeviceType.valueOf(value) }.getOrElse {
        throw AppException.Validation(
            code = "INVALID_DEVICE_TYPE",
            message = "deviceType must be one of ${DeviceType.entries.joinToString()}",
        )
    }

private fun LoginResult.toResponse() = TokenResponse(
    accessToken = accessToken,
    accessTokenExpiresAt = accessTokenExpiresAt,
    refreshToken = refreshToken,
    refreshTokenExpiresAt = refreshTokenExpiresAt,
    user = AuthenticatedUserResponse(id = userId, username = username, fullName = fullName, roles = roles),
)
