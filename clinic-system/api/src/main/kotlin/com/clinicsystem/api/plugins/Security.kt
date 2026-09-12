package com.clinicsystem.api.plugins

import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.AuthenticatedPrincipal
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.HttpHeaders
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.header

private const val BEARER_PREFIX = "Bearer "

/**
 * Verifies the caller's access token. Deliberately a plain suspend function called at the top
 * of a route handler rather than a Ktor `Authentication` provider: with only one auth scheme,
 * that plugin's pluggability buys nothing, and this way a 401 flows through the same
 * [AppException] → unified-error-envelope path as every other error.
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
 * Authenticates the caller, then loads their *current* [ClinicUser] row fresh from the database
 * (never trusting the token beyond who they are) and checks it's still active and holds
 * [permissionCode] per [ClinicUser.canAccess]. An account disabled or a permission revoked a
 * second ago is enforced on the very next request, not after the access token expires.
 */
suspend fun ApplicationCall.requirePermission(
    jwtService: JwtService,
    clinicUsers: ClinicUserRepository,
    permissionCode: String,
): ClinicUser {
    val principal = authenticate(jwtService)
    val user = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!user.isActive) {
        throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    }
    if (!user.canAccess(permissionCode)) {
        throw AppException.Forbidden(message = "Missing required permission: $permissionCode")
    }
    return user
}

/**
 * Authenticates the caller and confirms they may act within [clinicId] — either because it's
 * their own clinic, or because they're a super-admin (who can operate on any clinic, mirroring
 * the Flutter client's `PermissionProvider.enterClinic`/`exitClinic`).
 */
fun ApplicationCall.requireClinicAccess(user: ClinicUser, clinicId: String) {
    if (!user.isSuperAdmin && user.clinicId != clinicId) {
        throw AppException.Forbidden(message = "You do not have access to this clinic")
    }
}

/**
 * Authenticates the caller and requires they be an active super-admin — for platform-level
 * actions (creating a new clinic tenant, listing every clinic) that no single clinic's own
 * permission codes cover.
 */
suspend fun ApplicationCall.requireSuperAdmin(jwtService: JwtService, clinicUsers: ClinicUserRepository): ClinicUser {
    val principal = authenticate(jwtService)
    val user = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!user.isActive) {
        throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    }
    if (!user.isSuperAdmin) {
        throw AppException.Forbidden(message = "Only a super-admin can do this")
    }
    return user
}
