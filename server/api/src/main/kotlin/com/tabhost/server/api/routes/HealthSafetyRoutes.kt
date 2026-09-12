package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.HealthSafetyCheckResponse
import com.tabhost.server.api.dto.PerformHealthSafetyCheckRequest
import com.tabhost.server.api.plugins.requirePermission
import com.tabhost.server.core.error.AppException
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.patients.HealthSafetyService
import com.tabhost.server.patients.safety.HealthSafetyCheck
import com.tabhost.server.patients.safety.HealthSafetyResult
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route

private const val PERMISSION_PATIENTS_READ = "patients.read"
private const val PERMISSION_HEALTH_SAFETY_PERFORM = "health_safety.perform"

/**
 * Its own permission ([PERMISSION_HEALTH_SAFETY_PERFORM]), separate from `patients.update`:
 * performing this check is a distinct clinical gate, not a routine edit to the patient record.
 */
fun Route.healthSafetyRoutes(healthSafety: HealthSafetyService, rbac: RbacRepository, jwtService: JwtService) {
    route("/api/v1/patients/{id}/health-safety-checks") {
        get {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val patientId = call.parameters["id"]
                ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing patient id")
            call.respond(healthSafety.listChecks(patientId).map { it.toResponse() })
        }

        post {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_HEALTH_SAFETY_PERFORM)
            val patientId = call.parameters["id"]
                ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing patient id")
            val request = call.receive<PerformHealthSafetyCheckRequest>()

            val check = healthSafety.performCheck(
                patientId = patientId,
                result = request.result.toResult(),
                notes = request.notes,
                medicalFlags = request.medicalFlags,
                actorUserId = principal.userId,
                ipAddress = call.request.local.remoteHost,
            )
            call.respond(HttpStatusCode.Created, check.toResponse())
        }
    }
}

private fun String.toResult(): HealthSafetyResult =
    runCatching { HealthSafetyResult.valueOf(this) }.getOrElse {
        throw AppException.Validation(
            code = "INVALID_RESULT",
            message = "result must be one of ${HealthSafetyResult.entries.joinToString()}",
        )
    }

private fun HealthSafetyCheck.toResponse() = HealthSafetyCheckResponse(
    id = id,
    patientId = patientId,
    checkDate = checkDate,
    result = result.name,
    checkedByUserId = checkedByUserId,
    notes = notes,
    medicalFlags = medicalFlags,
    createdAt = createdAt,
)
