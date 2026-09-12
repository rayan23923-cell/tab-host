package com.tabhost.server.api.plugins

import com.tabhost.server.core.error.AppException
import com.tabhost.server.identity.auth.AuthenticatedPrincipal
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.rbac.RbacRepository
import io.ktor.http.HttpHeaders
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.header

private const val BEARER_PREFIX = "Bearer "

/**
 * Verifies the caller's access token. Deliberately a plain suspend function called at the
 * top of a route handler rather than a Ktor `Authentication` provider: with only one auth
 * scheme, that plugin's pluggability buys nothing, and this way a 401 flows through the
 * same [AppException] → unified-error-envelope path as every other error.
 */
suspend fun ApplicationCall.authenticate(jwtService: JwtService): AuthenticatedPrincipal {
    val header = request.header(HttpHeaders.Authorization)
        ?: throw AppException.Unauthorized(message = "Missing Authorization header")
    if (!header.startsWith(BEARER_PREFIX)) {
        throw AppException.Unauthorized(message = "Authorization header must be a Bearer token")
    }

    val token = header.removePrefix(BEARER_PREFIX)
    return jwtService.verifyAccessToken(token)
        ?: throw AppException.Unauthorized(message = "Access token is invalid or expired")
}

/**
 * Authenticates the caller, then checks their *current* effective permissions (resolved
 * fresh from the database, never from token claims) include [permissionCode]. A permission
 * revoked a second ago is enforced on the very next request, not after the access token expires.
 */
suspend fun ApplicationCall.requirePermission(
    jwtService: JwtService,
    rbac: RbacRepository,
    permissionCode: String,
): AuthenticatedPrincipal {
    val principal = authenticate(jwtService)
    val permissions = rbac.effectivePermissionCodes(principal.userId)
    if (permissionCode !in permissions) {
        throw AppException.Forbidden(message = "Missing required permission: $permissionCode")
    }
    return principal
}
