package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.RoleResponse
import com.clinicsystem.api.dto.RoleTemplateRequest
import com.clinicsystem.api.dto.RoleTemplateResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.roles.RoleTemplate
import com.clinicsystem.identity.roles.RoleTemplateService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserRole
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.put
import io.ktor.server.routing.route

/** Matches the Flutter client's own `system_users` feature code — the same one that already
 * gates staff-account management, since managing role templates is part of the same admin job. */
private const val PERMISSION_SYSTEM_USERS = "system_users"

fun Route.roleRoutes(roleTemplates: RoleTemplateService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/roles") {
        get {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            call.respond(UserRole.entries.map { RoleResponse(name = it.name) })
        }
    }

    route("/api/v1/clinics/{clinicId}/role-templates") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(roleTemplates.listTemplates(clinicId).map { it.toResponse() })
        }
        put("/{role}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val role = call.role()
            val request = call.receive<RoleTemplateRequest>()
            val saved = roleTemplates.upsertTemplate(clinicId, role, request.permissions)
            call.respond(saved.toResponse())
        }
    }
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.role(): UserRole {
    val raw = parameters["role"] ?: throw AppException.Validation(code = "MISSING_ROLE", message = "Missing role")
    return runCatching { UserRole.valueOf(raw) }.getOrElse {
        throw AppException.Validation(code = "INVALID_ROLE", message = "role must be one of ${UserRole.entries.joinToString()}")
    }
}

private fun RoleTemplate.toResponse() = RoleTemplateResponse(clinicId = clinicId, role = role.name, permissions = permissions)
