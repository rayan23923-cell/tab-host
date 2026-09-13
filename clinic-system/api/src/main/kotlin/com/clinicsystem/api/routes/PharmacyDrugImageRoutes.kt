package com.clinicsystem.api.routes

import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyDrug
import com.clinicsystem.pharmacy.PharmacyDrugImageService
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
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import io.ktor.utils.io.toByteArray

/** Matches the Flutter client's own `pharmacy` permission group — a drug's photo is part of the
 * drug record, gated the same way every other pharmacy sub-resource already is (unlike a user's
 * own avatar, no self-vs-admin distinction applies here). */
private const val PERMISSION_PHARMACY = "pharmacy"

fun Route.pharmacyDrugImageRoutes(
    drugImages: PharmacyDrugImageService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/pharmacy-drugs/{id}/image") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val drug = call.findDrugInClinic(drugImages, clinicId)
            val bytes = drugImages.readBytes(drug).readBytes()
            call.respondBytes(bytes, ContentType.parse(drug.imageContentType ?: "application/octet-stream"))
        }

        put {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val drug = call.findDrugInClinic(drugImages, clinicId)

            var contentType = "application/octet-stream"
            var bytes: ByteArray? = null
            val multipart = call.receiveMultipart()
            multipart.forEachPart { part ->
                if (part is PartData.FileItem && bytes == null) {
                    contentType = part.contentType?.toString() ?: contentType
                    bytes = part.provider().toByteArray()
                }
                part.dispose()
            }
            val imageBytes = bytes ?: throw AppException.Validation(code = "MISSING_FILE", message = "No file part found in the request")

            val updated = drugImages.upload(drug, contentType, imageBytes)
            call.respond(HttpStatusCode.OK, updated.toResponse())
        }

        delete {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val drug = call.findDrugInClinic(drugImages, clinicId)
            drugImages.delete(drug)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findDrugInClinic(drugImages: PharmacyDrugImageService, clinicId: String): PharmacyDrug {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing pharmacy drug id")
    val drug = drugImages.getDrug(id)
    if (drug.clinicId != clinicId) throw AppException.NotFound(code = "PHARMACY_DRUG_NOT_FOUND", message = "Pharmacy drug not found")
    return drug
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")
