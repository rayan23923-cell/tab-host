package com.clinicsystem.api.routes

import com.clinicsystem.api.plugins.clientAddress
import com.clinicsystem.api.dto.CreatePatientRequest
import com.clinicsystem.api.dto.PatientResponse
import com.clinicsystem.api.dto.ShareCaseRequest
import com.clinicsystem.api.dto.UpdatePatientRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.realtime.broadcastCaseShared
import com.clinicsystem.api.realtime.broadcastRefresh
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.patients.Patient
import com.clinicsystem.patients.PatientService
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

/** Matches the Flutter client's own `patients` feature code. */
private const val PERMISSION_PATIENTS = "patients"

fun Route.patientRoutes(patients: PatientService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/patients") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val includeArchived = call.request.queryParameters["includeArchived"] == "true"
            call.respond(patients.listPatients(clinicId, includeArchived).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreatePatientRequest>()

            if (request.name.isBlank()) {
                throw AppException.Validation(code = "INVALID_NAME", message = "Patient name must not be blank")
            }

            val patient = patients.createPatient(
                clinicId = clinicId,
                name = request.name,
                age = request.age,
                sex = request.sex,
                createdById = caller.id,
                id = request.id,
                actorUserId = caller.id,
                ipAddress = call.remoteAddress(),
            )
            broadcastRefresh(clinicId, "patient_updated", patientId = patient.id)
            call.respond(HttpStatusCode.Created, patient.toResponse())
        }

        get("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(call.findPatientInClinic(patients, clinicId).toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPatientInClinic(patients, clinicId)
            val request = call.receive<UpdatePatientRequest>()

            val updated = patients.updatePatient(existing.id, actorUserId = caller.id, ipAddress = call.remoteAddress()) {
                it.copy(
                    name = request.name,
                    age = request.age,
                    sex = request.sex,
                    phone = request.phone,
                    address = request.address,
                    email = request.email,
                    medicalHistory = request.medicalHistory,
                    allergies = request.allergies,
                    currentMedications = request.currentMedications,
                    chiefComplaint = request.chiefComplaint,
                    diagnosis = request.diagnosis,
                    additionalExamNotes = request.additionalExamNotes,
                    maritalStatus = request.maritalStatus,
                    isPregnant = request.isPregnant,
                    occupation = request.occupation,
                    referralDoctor = request.referralDoctor,
                    drugSensitivity = request.drugSensitivity,
                    appointmentDoctor = request.appointmentDoctor,
                    appointmentDoctorId = request.appointmentDoctorId,
                    appointmentStatus = request.appointmentStatus,
                    appointmentNotes = request.appointmentNotes,
                    appointmentRoom = request.appointmentRoom,
                    isArchived = request.isArchived,
                    nextVisit = request.nextVisit,
                    nextVisitEnd = request.nextVisitEnd,
                    clinicalDataJson = Json.encodeToString(JsonElement.serializer(), request.clinicalData),
                )
            }
            broadcastRefresh(clinicId, "patient_updated", patientId = updated.id)
            call.respond(updated.toResponse())
        }

        put("/{id}/share") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPatientInClinic(patients, clinicId)
            val request = call.receive<ShareCaseRequest>()

            if (request.doctorIds.isEmpty()) {
                throw AppException.Validation(code = "INVALID_DOCTOR_IDS", message = "At least one doctor id is required")
            }

            val updated = patients.shareWithDoctors(
                id = existing.id,
                doctorIds = request.doctorIds,
                actorUserId = caller.id,
                ipAddress = call.remoteAddress(),
            )
            broadcastCaseShared(
                clinicId = clinicId,
                patientId = updated.id,
                patientName = updated.name,
                sharedByName = caller.username,
                sharedWithDoctorIds = request.doctorIds,
            )
            call.respond(updated.toResponse())
        }

        delete("/{id}/share/{doctorId}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPatientInClinic(patients, clinicId)
            val doctorId = call.parameters["doctorId"]
                ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing doctor id")

            val updated = patients.unshareWithDoctor(
                id = existing.id,
                doctorId = doctorId,
                actorUserId = caller.id,
                ipAddress = call.remoteAddress(),
            )
            broadcastRefresh(clinicId, "patient_updated", patientId = updated.id)
            call.respond(updated.toResponse())
        }
    }
}

private suspend fun ApplicationCall.findPatientInClinic(patients: PatientService, clinicId: String): Patient {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing patient id")
    val patient = patients.getPatient(id)
    if (patient.clinicId != clinicId) {
        throw AppException.NotFound(code = "PATIENT_NOT_FOUND", message = "Patient not found")
    }
    return patient
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.remoteAddress(): String = clientAddress()

private fun Patient.toResponse() = PatientResponse(
    id = id,
    clinicId = clinicId,
    name = name,
    age = age,
    sex = sex,
    phone = phone,
    address = address,
    email = email,
    medicalHistory = medicalHistory,
    allergies = allergies,
    currentMedications = currentMedications,
    chiefComplaint = chiefComplaint,
    diagnosis = diagnosis,
    additionalExamNotes = additionalExamNotes,
    maritalStatus = maritalStatus,
    isPregnant = isPregnant,
    occupation = occupation,
    referralDoctor = referralDoctor,
    drugSensitivity = drugSensitivity,
    appointmentDoctor = appointmentDoctor,
    appointmentDoctorId = appointmentDoctorId,
    appointmentStatus = appointmentStatus,
    appointmentNotes = appointmentNotes,
    appointmentRoom = appointmentRoom,
    isArchived = isArchived,
    createdById = createdById,
    sharedWithDoctorIds = sharedWithDoctorIds,
    nextVisit = nextVisit,
    nextVisitEnd = nextVisitEnd,
    clinicalData = Json.parseToJsonElement(clinicalDataJson),
    createdAt = createdAt,
    updatedAt = updatedAt,
)
