package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PatientFileResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.patients.PatientFile
import com.clinicsystem.patients.PatientFileService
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
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import io.ktor.utils.io.toByteArray

/** Matches the Flutter client's own `patients` feature code — photos/radiographs are part of
 * the patient record, gated the same way every other patient sub-resource already is. */
private const val PERMISSION_PATIENTS = "patients"

fun Route.patientFileRoutes(patientFiles: PatientFileService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/patients/{patientId}/files") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val patientId = call.patientId()
            call.respond(patientFiles.listFiles(patientId).filter { it.clinicId == clinicId }.map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val patientId = call.patientId()
            val kind = call.request.queryParameters["kind"]
                ?: throw AppException.Validation(code = "MISSING_KIND", message = "Missing kind query parameter (photo|radiograph)")

            var fileName = "upload"
            var contentType = "application/octet-stream"
            var bytes: ByteArray? = null

            val multipart = call.receiveMultipart()
            multipart.forEachPart { part ->
                if (part is PartData.FileItem && bytes == null) {
                    fileName = part.originalFileName ?: fileName
                    contentType = part.contentType?.toString() ?: contentType
                    bytes = part.provider().toByteArray()
                }
                part.dispose()
            }
            val fileBytes = bytes ?: throw AppException.Validation(code = "MISSING_FILE", message = "No file part found in the request")

            val saved = patientFiles.uploadFile(
                clinicId = clinicId,
                patientId = patientId,
                kind = kind,
                originalFileName = fileName,
                contentType = contentType,
                bytes = fileBytes,
            )
            call.respond(HttpStatusCode.Created, saved.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/files/{fileId}") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val file = call.findFileInClinic(patientFiles, clinicId)
            val bytes = patientFiles.readBytes(file).readBytes()
            call.respondBytes(bytes, ContentType.parse(file.contentType))
        }

        delete {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val file = call.findFileInClinic(patientFiles, clinicId)
            patientFiles.deleteFile(file.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findFileInClinic(patientFiles: PatientFileService, clinicId: String): PatientFile {
    val id = parameters["fileId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing file id")
    val file = patientFiles.getFile(id)
    if (file.clinicId != clinicId) throw AppException.NotFound(code = "PATIENT_FILE_NOT_FOUND", message = "Patient file not found")
    return file
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.patientId(): String =
    parameters["patientId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing patient id")

private fun PatientFile.toResponse() = PatientFileResponse(
    id = id,
    clinicId = clinicId,
    patientId = patientId,
    kind = kind,
    originalFileName = originalFileName,
    contentType = contentType,
    sizeBytes = sizeBytes,
    url = "/api/v1/clinics/$clinicId/files/$id",
    createdAt = createdAt,
)
