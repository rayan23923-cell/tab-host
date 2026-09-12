package com.clinicsystem.api.routes

import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserProfileImageService
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.content.PartData
import io.ktor.http.content.forEachPart
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receiveMultipart
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import io.ktor.utils.io.toByteArray

/** Matches the client's own `system_users` feature code — an admin managing someone else's
 * avatar is the same privilege as managing that staff account at all. */
private const val PERMISSION_SYSTEM_USERS = "system_users"

/**
 * A user's own avatar isn't gated by a single feature code the way most resources are: every
 * active account — regardless of permissions — must be able to upload/replace/remove its own
 * profile image, while only a `system_users` admin may do it for someone else. Viewing one is
 * looser still: any active member of the same clinic can see a colleague's avatar (it's already
 * shown in the staff list), so GET only checks clinic membership, not self-or-admin.
 */
fun Route.userProfileImageRoutes(
    profileImages: UserProfileImageService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/users/{id}/profile-image") {
        get {
            val clinicId = call.clinicId()
            call.requireClinicMember(jwtService, clinicUsers, clinicId)
            val target = call.findUserInClinic(clinicUsers, clinicId)
            val bytes = profileImages.readBytes(target).readBytes()
            call.respondBytes(bytes, ContentType.parse(target.profileImageContentType ?: "application/octet-stream"))
        }

        put {
            val clinicId = call.clinicId()
            call.requireSelfOrSystemUsersAdmin(jwtService, clinicUsers, call.userId())
            val target = call.findUserInClinic(clinicUsers, clinicId)

            var contentType = "application/octet-stream"
            var bytes: ByteArray? = null
            val multipart = call.receiveMultipart()
            multipart.forEachPart { part ->
                if (part is PartData.FileItem && bytes == null) {
                    contentType = part.contentType?.toString() ?: contentType
                    bytes = part.provider().toByteArray()
                }
                part.dispose()
            }
            val imageBytes = bytes ?: throw AppException.Validation(code = "MISSING_FILE", message = "No file part found in the request")

            val updated = profileImages.upload(target, contentType, imageBytes)
            call.respond(HttpStatusCode.OK, updated.toResponse())
        }

        delete {
            val clinicId = call.clinicId()
            call.requireSelfOrSystemUsersAdmin(jwtService, clinicUsers, call.userId())
            val target = call.findUserInClinic(clinicUsers, clinicId)
            profileImages.delete(target)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.requireClinicMember(
    jwtService: JwtService,
    clinicUsers: ClinicUserRepository,
    clinicId: String,
): ClinicUser {
    val principal = authenticate(jwtService)
    val caller = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!caller.isActive) {
        throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    }
    requireClinicAccess(caller, clinicId)
    return caller
}

private suspend fun ApplicationCall.requireSelfOrSystemUsersAdmin(
    jwtService: JwtService,
    clinicUsers: ClinicUserRepository,
    targetUserId: String,
): ClinicUser {
    val principal = authenticate(jwtService)
    val caller = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!caller.isActive) {
        throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    }
    if (caller.id != targetUserId && !caller.canAccess(PERMISSION_SYSTEM_USERS)) {
        throw AppException.Forbidden(message = "You may only manage your own profile image")
    }
    return caller
}

private suspend fun ApplicationCall.findUserInClinic(clinicUsers: ClinicUserRepository, clinicId: String): ClinicUser {
    val id = userId()
    return clinicUsers.findById(id)
        ?.takeIf { it.clinicId == clinicId }
        ?: throw AppException.NotFound(code = "USER_NOT_FOUND", message = "User not found")
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.userId(): String =
    parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing user id")
