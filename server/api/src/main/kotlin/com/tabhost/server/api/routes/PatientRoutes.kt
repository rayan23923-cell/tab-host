package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.AddAllergyRequest
import com.tabhost.server.api.dto.AddMedicalHistoryRequest
import com.tabhost.server.api.dto.AllergyResponse
import com.tabhost.server.api.dto.CreatePatientRequest
import com.tabhost.server.api.dto.MedicalHistoryResponse
import com.tabhost.server.api.dto.PatientContactRequest
import com.tabhost.server.api.dto.PatientContactResponse
import com.tabhost.server.api.dto.PatientDocumentResponse
import com.tabhost.server.api.dto.PatientResponse
import com.tabhost.server.api.dto.UpdatePatientRequest
import com.tabhost.server.api.plugins.requirePermission
import com.tabhost.server.core.error.AppException
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.patients.PatientService
import com.tabhost.server.patients.contact.PatientContact
import com.tabhost.server.patients.medical.AllergyEntry
import com.tabhost.server.patients.medical.AllergySeverity
import com.tabhost.server.patients.medical.MedicalHistoryEntry
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.patient.Patient
import io.ktor.http.ContentDisposition
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.content.PartData
import io.ktor.http.content.forEachPart
import io.ktor.server.request.receive
import io.ktor.server.request.receiveMultipart
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import io.ktor.utils.io.toByteArray

private const val PERMISSION_PATIENTS_READ = "patients.read"
private const val PERMISSION_PATIENTS_CREATE = "patients.create"
private const val PERMISSION_PATIENTS_UPDATE = "patients.update"

fun Route.patientRoutes(patients: PatientService, rbac: RbacRepository, jwtService: JwtService) {
    route("/api/v1/patients") {
        get {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            call.respond(patients.listPatients().map { it.toResponse() })
        }

        post {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_CREATE)
            val request = call.receive<CreatePatientRequest>()
            val patient = patients.createPatient(
                fullName = request.fullName,
                dateOfBirth = request.dateOfBirth,
                gender = request.gender.toGender(),
                nationalId = request.nationalId,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(HttpStatusCode.Created, patient.toResponse())
        }

        get("/{id}") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val id = call.patientId()
            call.respond(patients.getPatient(id).toResponse())
        }

        put("/{id}") {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_UPDATE)
            val id = call.patientId()
            val request = call.receive<UpdatePatientRequest>()
            val patient = patients.updatePatient(
                id = id,
                fullName = request.fullName,
                dateOfBirth = request.dateOfBirth,
                gender = request.gender.toGender(),
                nationalId = request.nationalId,
                isActive = request.isActive,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(patient.toResponse())
        }

        get("/{id}/contact") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val id = call.patientId()
            val contact = patients.getContact(id) ?: throw AppException.NotFound(
                code = "CONTACT_NOT_FOUND",
                message = "No contact details recorded for this patient",
            )
            call.respond(contact.toResponse())
        }

        put("/{id}/contact") {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_UPDATE)
            val id = call.patientId()
            val request = call.receive<PatientContactRequest>()
            val contact = patients.upsertContact(
                patientId = id,
                phone = request.phone,
                email = request.email,
                address = request.address,
                emergencyContactName = request.emergencyContactName,
                emergencyContactPhone = request.emergencyContactPhone,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(contact.toResponse())
        }

        get("/{id}/medical-history") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val id = call.patientId()
            call.respond(patients.listMedicalHistory(id).map { it.toResponse() })
        }

        post("/{id}/medical-history") {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_UPDATE)
            val id = call.patientId()
            val request = call.receive<AddMedicalHistoryRequest>()
            val entry = patients.addMedicalHistory(
                patientId = id,
                diagnosis = request.diagnosis,
                diagnosedAt = request.diagnosedAt,
                notes = request.notes,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(HttpStatusCode.Created, entry.toResponse())
        }

        get("/{id}/allergies") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val id = call.patientId()
            call.respond(patients.listAllergies(id).map { it.toResponse() })
        }

        post("/{id}/allergies") {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_UPDATE)
            val id = call.patientId()
            val request = call.receive<AddAllergyRequest>()
            val entry = patients.addAllergy(
                patientId = id,
                allergen = request.allergen,
                severity = request.severity.toSeverity(),
                reaction = request.reaction,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(HttpStatusCode.Created, entry.toResponse())
        }

        get("/{id}/documents") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            val id = call.patientId()
            call.respond(patients.listDocuments(id).map { it.toResponse() })
        }

        post("/{id}/documents") {
            val principal = call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_UPDATE)
            val id = call.patientId()

            var fileName: String? = null
            var mimeType: String = ContentType.Application.OctetStream.toString()
            var bytes: ByteArray? = null
            call.receiveMultipart().forEachPart { part ->
                if (part is PartData.FileItem && bytes == null) {
                    fileName = part.originalFileName ?: "upload"
                    mimeType = part.contentType?.toString() ?: mimeType
                    bytes = part.provider().toByteArray()
                }
                part.release()
            }
            val uploadedBytes = bytes
                ?: throw AppException.Validation(code = "MISSING_FILE", message = "No file part found in the upload")

            val document = patients.uploadDocument(
                patientId = id,
                fileName = fileName ?: "upload",
                mimeType = mimeType,
                bytes = uploadedBytes,
                actorUserId = principal.userId,
                ipAddress = call.remoteAddress(),
            )
            call.respond(HttpStatusCode.Created, document.toResponse())
        }

        get("/{id}/documents/{documentId}") {
            call.requirePermission(jwtService, rbac, PERMISSION_PATIENTS_READ)
            call.patientId() // validates the path, keeps documents scoped under their patient
            val documentId = call.parameters["documentId"]
                ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing document id")

            val (metadata, bytes) = patients.downloadDocument(documentId)
            call.response.header(
                HttpHeaders.ContentDisposition,
                ContentDisposition.Attachment.withParameter(ContentDisposition.Parameters.FileName, metadata.fileName).toString(),
            )
            call.respondBytes(bytes, contentType = ContentType.parse(metadata.mimeType))
        }
    }
}

private fun io.ktor.server.application.ApplicationCall.patientId(): String =
    parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing patient id")

private fun io.ktor.server.application.ApplicationCall.remoteAddress(): String =
    request.local.remoteHost

private fun String.toGender(): Gender =
    runCatching { Gender.valueOf(this) }.getOrElse {
        throw AppException.Validation(code = "INVALID_GENDER", message = "gender must be one of ${Gender.entries.joinToString()}")
    }

private fun String.toSeverity(): AllergySeverity =
    runCatching { AllergySeverity.valueOf(this) }.getOrElse {
        throw AppException.Validation(
            code = "INVALID_SEVERITY",
            message = "severity must be one of ${AllergySeverity.entries.joinToString()}",
        )
    }

private fun Patient.toResponse() = PatientResponse(
    id = id,
    fullName = fullName,
    dateOfBirth = dateOfBirth,
    gender = gender.name,
    nationalId = nationalId,
    isActive = isActive,
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun PatientContact.toResponse() = PatientContactResponse(
    patientId = patientId,
    phone = phone,
    email = email,
    address = address,
    emergencyContactName = emergencyContactName,
    emergencyContactPhone = emergencyContactPhone,
)

private fun MedicalHistoryEntry.toResponse() = MedicalHistoryResponse(
    id = id,
    patientId = patientId,
    diagnosis = diagnosis,
    diagnosedAt = diagnosedAt,
    notes = notes,
    recordedAt = recordedAt,
)

private fun AllergyEntry.toResponse() = AllergyResponse(
    id = id,
    patientId = patientId,
    allergen = allergen,
    severity = severity.name,
    reaction = reaction,
    recordedAt = recordedAt,
)

private fun com.tabhost.server.patients.document.PatientDocument.toResponse() = PatientDocumentResponse(
    id = id,
    patientId = patientId,
    fileName = fileName,
    mimeType = mimeType,
    sizeBytes = sizeBytes,
    uploadedByUserId = uploadedByUserId,
    uploadedAt = uploadedAt,
)
