package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.MedicalConditionRequest
import com.clinicsystem.api.dto.MedicalConditionResponse
import com.clinicsystem.api.dto.OralConditionRequest
import com.clinicsystem.api.dto.OralConditionResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.conditions.MedicalCondition
import com.clinicsystem.conditions.MedicalConditionService
import com.clinicsystem.conditions.OralCondition
import com.clinicsystem.conditions.OralConditionService
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route

/** Matches the Flutter client's own `medical_conditions` permission group — there is no
 * separate group for oral conditions in the client, so both catalogs share it. */
private const val PERMISSION_CONDITIONS = "medical_conditions"

fun Route.conditionsRoutes(
    medicalConditions: MedicalConditionService,
    oralConditions: OralConditionService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/medical-conditions") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(medicalConditions.listConditions(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<MedicalConditionRequest>()
            val condition = medicalConditions.createCondition(
                clinicId = clinicId,
                name = request.name,
                category = request.category,
                imagePath = request.imagePath,
                isLocked = request.isLocked,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, condition.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findMedicalConditionInClinic(medicalConditions, clinicId)
            val request = call.receive<MedicalConditionRequest>()
            val updated = medicalConditions.updateCondition(existing.id) {
                it.copy(name = request.name, category = request.category, imagePath = request.imagePath, isLocked = request.isLocked)
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findMedicalConditionInClinic(medicalConditions, clinicId)
            medicalConditions.deleteCondition(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/oral-conditions") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(oralConditions.listConditions(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<OralConditionRequest>()
            val condition = oralConditions.createCondition(
                clinicId = clinicId,
                name = request.name,
                category = request.category,
                imagePath = request.imagePath,
                isLocked = request.isLocked,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, condition.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findOralConditionInClinic(oralConditions, clinicId)
            val request = call.receive<OralConditionRequest>()
            val updated = oralConditions.updateCondition(existing.id) {
                it.copy(name = request.name, category = request.category, imagePath = request.imagePath, isLocked = request.isLocked)
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_CONDITIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findOralConditionInClinic(oralConditions, clinicId)
            oralConditions.deleteCondition(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findMedicalConditionInClinic(service: MedicalConditionService, clinicId: String): MedicalCondition {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing condition id")
    val condition = service.getCondition(id)
    if (condition.clinicId != clinicId) throw AppException.NotFound(code = "MEDICAL_CONDITION_NOT_FOUND", message = "Medical condition not found")
    return condition
}

private suspend fun ApplicationCall.findOralConditionInClinic(service: OralConditionService, clinicId: String): OralCondition {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing condition id")
    val condition = service.getCondition(id)
    if (condition.clinicId != clinicId) throw AppException.NotFound(code = "ORAL_CONDITION_NOT_FOUND", message = "Oral condition not found")
    return condition
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun MedicalCondition.toResponse() = MedicalConditionResponse(
    id = id, clinicId = clinicId, name = name, category = category, imagePath = imagePath, isLocked = isLocked,
)

private fun OralCondition.toResponse() = OralConditionResponse(
    id = id, clinicId = clinicId, name = name, category = category, imagePath = imagePath, isLocked = isLocked,
)
