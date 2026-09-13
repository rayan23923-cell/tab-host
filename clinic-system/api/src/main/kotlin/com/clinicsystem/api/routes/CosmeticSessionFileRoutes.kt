package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.CosmeticSessionFileResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.cosmetic.CosmeticSessionFile
import com.clinicsystem.cosmetic.CosmeticSessionFileService
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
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

/** Matches the Flutter client's own `cosmetic` permission group — before/after photos are part
 * of the session record, gated the same way every other cosmetic sub-resource already is. */
private const val PERMISSION_COSMETIC = "cosmetic"

fun Route.cosmeticSessionFileRoutes(sessionFiles: CosmeticSessionFileService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/cosmetic-sessions/{sessionId}/files") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val sessionId = call.sessionId()
            call.respond(sessionFiles.listFiles(sessionId).filter { it.clinicId == clinicId }.map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val sessionId = call.sessionId()
            val kind = call.request.queryParameters["kind"]
                ?: throw AppException.Validation(code = "MISSING_KIND", message = "Missing kind query parameter (before|after)")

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

            val saved = sessionFiles.uploadFile(
                clinicId = clinicId,
                sessionId = sessionId,
                kind = kind,
                originalFileName = fileName,
                contentType = contentType,
                bytes = fileBytes,
            )
            call.respond(HttpStatusCode.Created, saved.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/cosmetic-files/{fileId}") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val file = call.findFileInClinic(sessionFiles, clinicId)
            val bytes = sessionFiles.readBytes(file).readBytes()
            call.respondBytes(bytes, ContentType.parse(file.contentType))
        }

        delete {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val file = call.findFileInClinic(sessionFiles, clinicId)
            sessionFiles.deleteFile(file.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findFileInClinic(sessionFiles: CosmeticSessionFileService, clinicId: String): CosmeticSessionFile {
    val id = parameters["fileId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing file id")
    val file = sessionFiles.getFile(id)
    if (file.clinicId != clinicId) throw AppException.NotFound(code = "COSMETIC_SESSION_FILE_NOT_FOUND", message = "Cosmetic session file not found")
    return file
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.sessionId(): String =
    parameters["sessionId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing cosmetic session id")

private fun CosmeticSessionFile.toResponse() = CosmeticSessionFileResponse(
    id = id,
    clinicId = clinicId,
    sessionId = sessionId,
    kind = kind,
    originalFileName = originalFileName,
    contentType = contentType,
    sizeBytes = sizeBytes,
    url = "/api/v1/clinics/$clinicId/cosmetic-files/$id",
    createdAt = createdAt,
)
