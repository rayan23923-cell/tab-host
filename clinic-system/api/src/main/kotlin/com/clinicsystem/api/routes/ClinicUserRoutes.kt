package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.ClinicUserResponse
import com.clinicsystem.api.dto.CreateClinicUserRequest
import com.clinicsystem.api.dto.UpdateClinicUserRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.auth.PasswordHasher
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserRole
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import java.time.Instant

/** Matches the Flutter client's own `system_users` feature code for staff-account management. */
private const val PERMISSION_SYSTEM_USERS = "system_users"

fun Route.clinicUserRoutes(clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/users") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(clinicUsers.listForClinic(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateClinicUserRequest>()
            val username = request.username.trim()

            if (username.isBlank()) {
                throw AppException.Validation(code = "INVALID_USERNAME", message = "Username must not be blank")
            }
            if (request.password.isBlank()) {
                throw AppException.Validation(code = "INVALID_PASSWORD", message = "Password must not be blank")
            }
            if (clinicUsers.findByUsername(username).any { it.isActive }) {
                throw AppException.Conflict(code = "USERNAME_TAKEN", message = "This username is already in use")
            }
            val id = Ids.newId()
            // The app lets staff be added with a username only. email is the unique login key
            // column, so a blank one would make every second username-only user fail with
            // EMAIL_TAKEN and never be stored; give each its own placeholder instead.
            val email = request.email.trim().ifBlank { placeholderEmail(id) }
            if (clinicUsers.findByEmail(email) != null) {
                throw AppException.Conflict(code = "EMAIL_TAKEN", message = "This email is already in use")
            }
            val role = request.defaultRole.toRole()

            val now = Instant.now().toString()
            val user = ClinicUser(
                id = id,
                clinicId = clinicId,
                username = username,
                email = email,
                passwordHash = PasswordHasher.hash(request.password),
                defaultRole = role,
                permissions = request.permissions,
                isSuperAdmin = false,
                isActive = true,
                language = "en",
                profileImage = null,
                profileImageContentType = null,
                createdAt = now,
                updatedAt = now,
            )
            clinicUsers.insert(user)
            call.respond(HttpStatusCode.Created, user.toResponse())
        }

        get("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(call.findUserInClinic(clinicUsers, clinicId).toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findUserInClinic(clinicUsers, clinicId)

            val request = call.receive<UpdateClinicUserRequest>()
            val username = request.username.trim().ifBlank { existing.username }
            val email = request.email.trim().ifBlank { existing.email }
            if (clinicUsers.findByEmail(email)?.let { it.id != existing.id } == true) {
                throw AppException.Conflict(code = "EMAIL_TAKEN", message = "This email is already in use")
            }
            if (request.isActive && clinicUsers.findByUsername(username).any { it.id != existing.id && it.isActive }) {
                throw AppException.Conflict(code = "USERNAME_TAKEN", message = "This username is already in use")
            }

            val updated = existing.copy(
                username = username,
                email = email,
                defaultRole = request.defaultRole.toRole(),
                permissions = request.permissions,
                isActive = request.isActive,
                language = request.language,
                updatedAt = Instant.now().toString(),
            )
            clinicUsers.update(updated)
            call.respond(updated.toResponse())
        }
    }
}

private suspend fun io.ktor.server.application.ApplicationCall.findUserInClinic(
    clinicUsers: ClinicUserRepository,
    clinicId: String,
): ClinicUser {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing user id")
    val user = clinicUsers.findById(id)
        ?.takeIf { it.clinicId == clinicId }
        ?: throw AppException.NotFound(code = "USER_NOT_FOUND", message = "User not found")
    return user
}

private fun placeholderEmail(userId: String) = "$userId@users.azo.local"

private fun io.ktor.server.application.ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun String.toRole(): UserRole =
    runCatching { UserRole.valueOf(this) }.getOrElse {
        throw AppException.Validation(code = "INVALID_ROLE", message = "defaultRole must be one of ${UserRole.entries.joinToString()}")
    }

/** Also used by [com.clinicsystem.api.routes.userProfileImageRoutes] — kept `internal` so both
 * route files agree on exactly one place that turns a stored [ClinicUser.profileImage] path into
 * the URL clients fetch it from. */
internal fun ClinicUser.toResponse() = ClinicUserResponse(
    id = id,
    clinicId = clinicId,
    username = username,
    email = email,
    defaultRole = defaultRole.name,
    permissions = permissions,
    isSuperAdmin = isSuperAdmin,
    isActive = isActive,
    language = language,
    profileImage = if (profileImage != null) "/api/v1/clinics/$clinicId/users/$id/profile-image" else null,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
