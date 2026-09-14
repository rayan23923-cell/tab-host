package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.AuditLogResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.database.audit.AuditLog
import com.clinicsystem.database.audit.AuditLogRepository
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.server.application.ApplicationCall
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.route

/** Matches the Flutter client's own `system_users` feature code — reviewing who changed what is
 * an admin job, same gate as staff-account management. */
private const val PERMISSION_SYSTEM_USERS = "system_users"

fun Route.auditLogRoutes(auditLog: AuditLogRepository, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/audit-logs") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(auditLog.findForClinic(clinicId).map { it.toResponse() })
        }

        get("/{entityType}/{entityId}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_SYSTEM_USERS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val entityType = call.parameters["entityType"]
                ?: throw AppException.Validation(code = "MISSING_ENTITY_TYPE", message = "Missing entity type")
            val entityId = call.parameters["entityId"]
                ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing entity id")
            call.respond(auditLog.findForEntity(clinicId, entityType, entityId).map { it.toResponse() })
        }
    }
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun AuditLog.toResponse() = AuditLogResponse(
    id = id,
    clinicId = clinicId,
    userId = userId,
    action = action,
    entityType = entityType,
    entityId = entityId,
    occurredAt = occurredAt,
    oldValue = oldValue,
    newValue = newValue,
    ipAddress = ipAddress,
)
