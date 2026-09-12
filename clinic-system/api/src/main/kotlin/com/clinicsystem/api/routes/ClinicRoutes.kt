package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.ClinicResponse
import com.clinicsystem.api.dto.CreateClinicRequest
import com.clinicsystem.api.dto.UpdateClinicRequest
import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requireSuperAdmin
import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.auth.PasswordHasher
import com.clinicsystem.identity.clinic.Clinic
import com.clinicsystem.identity.clinic.ClinicRepository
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

/**
 * Creating, listing, and administering clinics (tenants) themselves — as opposed to the data
 * that lives *inside* one clinic. Only a super-admin can do any of this; see
 * [com.clinicsystem.api.plugins.requireSuperAdmin].
 */
fun Route.clinicRoutes(clinics: ClinicRepository, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics") {
        get {
            call.requireSuperAdmin(jwtService, clinicUsers)
            call.respond(clinics.listAll().map { it.toResponse() })
        }

        post {
            call.requireSuperAdmin(jwtService, clinicUsers)
            val request = call.receive<CreateClinicRequest>()

            if (request.name.isBlank()) {
                throw AppException.Validation(code = "INVALID_NAME", message = "Clinic name must not be blank")
            }
            if (clinicUsers.findByEmail(request.adminEmail) != null) {
                throw AppException.Conflict(code = "EMAIL_TAKEN", message = "This email is already in use")
            }

            val now = Instant.now().toString()
            val clinic = Clinic(
                id = Ids.newId(),
                name = request.name,
                isActive = true,
                address = request.address,
                phone = request.phone,
                settingsJson = "{}",
                createdAt = now,
            )
            clinics.insert(clinic)

            val admin = ClinicUser(
                id = Ids.newId(),
                clinicId = clinic.id,
                username = request.adminUsername,
                email = request.adminEmail,
                passwordHash = PasswordHasher.hash(request.adminPassword),
                defaultRole = UserRole.ADMIN,
                permissions = emptyList(),
                isSuperAdmin = false,
                isActive = true,
                language = "en",
                profileImage = null,
                profileImageContentType = null,
                createdAt = now,
                updatedAt = now,
            )
            clinicUsers.insert(admin)

            call.respond(HttpStatusCode.Created, clinic.toResponse())
        }

        get("/{id}") {
            val principal = call.authenticate(jwtService)
            val user = clinicUsers.findById(principal.userId)
                ?: throw AppException.Unauthorized(message = "Account no longer exists")
            val clinicId = call.clinicId()
            call.requireClinicAccess(user, clinicId)

            val clinic = clinics.findById(clinicId)
                ?: throw AppException.NotFound(code = "CLINIC_NOT_FOUND", message = "Clinic not found")
            call.respond(clinic.toResponse())
        }

        put("/{id}") {
            val principal = call.authenticate(jwtService)
            val user = clinicUsers.findById(principal.userId)
                ?: throw AppException.Unauthorized(message = "Account no longer exists")
            val clinicId = call.clinicId()
            call.requireClinicAccess(user, clinicId)
            if (!user.isSuperAdmin && user.defaultRole != UserRole.ADMIN) {
                throw AppException.Forbidden(message = "Only a clinic admin can update the clinic")
            }

            val existing = clinics.findById(clinicId)
                ?: throw AppException.NotFound(code = "CLINIC_NOT_FOUND", message = "Clinic not found")
            val request = call.receive<UpdateClinicRequest>()
            val updated = existing.copy(
                name = request.name,
                address = request.address,
                phone = request.phone,
                isActive = request.isActive,
            )
            clinics.update(updated)
            call.respond(updated.toResponse())
        }
    }
}

private fun io.ktor.server.application.ApplicationCall.clinicId(): String =
    parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun Clinic.toResponse() = ClinicResponse(
    id = id,
    name = name,
    isActive = isActive,
    address = address,
    phone = phone,
    createdAt = createdAt,
)
