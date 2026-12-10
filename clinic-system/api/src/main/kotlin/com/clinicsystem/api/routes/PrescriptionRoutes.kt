package com.clinicsystem.api.routes

import com.clinicsystem.api.realtime.notifyNewRequest
import com.clinicsystem.api.realtime.notifyResultReady
import com.clinicsystem.api.dto.CreatePrescriptionRequest
import com.clinicsystem.api.dto.PrescriptionResponse
import com.clinicsystem.api.dto.UpdatePrescriptionStatusRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.prescriptions.Prescription
import com.clinicsystem.prescriptions.PrescriptionService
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Matches the Flutter client's own `prescription` permission group. */
private const val PERMISSION_PRESCRIPTIONS = "prescription"

fun Route.prescriptionRoutes(prescriptions: PrescriptionService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/prescriptions") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PRESCRIPTIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(prescriptions.listPrescriptions(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PRESCRIPTIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreatePrescriptionRequest>()

            if (request.patientName.isBlank()) {
                throw AppException.Validation(code = "INVALID_PATIENT_NAME", message = "Patient name must not be blank")
            }

            val prescription = prescriptions.createPrescription(
                clinicId = clinicId,
                patientId = request.patientId,
                patientName = request.patientName,
                age = request.age,
                sex = request.sex,
                notes = request.notes,
                prefix = request.prefix,
                suffix = request.suffix,
                requestedByDoctorId = request.requestedByDoctorId,
                requestedByDoctorName = request.requestedByDoctorName,
                date = request.date,
                drugsJson = Json.encodeToString(JsonElement.serializer(), request.drugs),
                createdById = caller.id,
                id = request.id,
            )
            notifyNewRequest(clinicId, "pharmacy_request", "وصفة جديدة", prescription.patientName, caller.id)
            call.respond(HttpStatusCode.Created, prescription.toResponse())
        }

        get("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PRESCRIPTIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(call.findPrescriptionInClinic(prescriptions, clinicId).toResponse())
        }

        put("/{id}/status") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PRESCRIPTIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPrescriptionInClinic(prescriptions, clinicId)
            val request = call.receive<UpdatePrescriptionStatusRequest>()
            val id = call.parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing prescription id")
            val updated = prescriptions.updateStatus(id, request.status)
            notifyResultReady(clinicId, "الوصفة جاهزة", updated.patientName, existing.status, updated.status, updated.requestedByDoctorId, caller.id)
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PRESCRIPTIONS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPrescriptionInClinic(prescriptions, clinicId)
            prescriptions.deletePrescription(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findPrescriptionInClinic(prescriptions: PrescriptionService, clinicId: String): Prescription {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing prescription id")
    val prescription = prescriptions.getPrescription(id)
    if (prescription.clinicId != clinicId) {
        throw AppException.NotFound(code = "PRESCRIPTION_NOT_FOUND", message = "Prescription not found")
    }
    return prescription
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun Prescription.toResponse() = PrescriptionResponse(
    id = id,
    clinicId = clinicId,
    patientId = patientId,
    patientName = patientName,
    age = age,
    sex = sex,
    notes = notes,
    prefix = prefix,
    suffix = suffix,
    requestedByDoctorId = requestedByDoctorId,
    requestedByDoctorName = requestedByDoctorName,
    status = status,
    date = date,
    drugs = Json.parseToJsonElement(drugsJson),
    createdById = createdById,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
