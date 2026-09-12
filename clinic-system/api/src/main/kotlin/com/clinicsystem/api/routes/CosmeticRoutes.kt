package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.CosmeticCatalogServiceRequest
import com.clinicsystem.api.dto.CosmeticCatalogServiceResponse
import com.clinicsystem.api.dto.CosmeticPackageRequest
import com.clinicsystem.api.dto.CosmeticPackageResponse
import com.clinicsystem.api.dto.CosmeticSessionRequest
import com.clinicsystem.api.dto.CosmeticSessionResponse
import com.clinicsystem.api.dto.CosmeticSettingsRequest
import com.clinicsystem.api.dto.CosmeticSettingsResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.cosmetic.CosmeticCatalogServiceService
import com.clinicsystem.cosmetic.CosmeticPackageService
import com.clinicsystem.cosmetic.CosmeticSessionService
import com.clinicsystem.cosmetic.CosmeticSettingsService
import com.clinicsystem.cosmetic.CosmeticCatalogService as CosmeticCatalogServiceModel
import com.clinicsystem.cosmetic.CosmeticPackage as CosmeticPackageModel
import com.clinicsystem.cosmetic.CosmeticSession as CosmeticSessionModel
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.delete
import io.ktor.server.routing.route
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Matches the Flutter client's own `cosmetic` permission group. */
private const val PERMISSION_COSMETIC = "cosmetic"

fun Route.cosmeticRoutes(
    sessions: CosmeticSessionService,
    packages: CosmeticPackageService,
    catalog: CosmeticCatalogServiceService,
    settings: CosmeticSettingsService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/cosmetic-sessions") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(sessions.listSessions(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CosmeticSessionRequest>()
            val created = sessions.createSession(
                clinicId = clinicId,
                patientId = request.patientId,
                patientName = request.patientName,
                date = request.date,
                priceIQD = request.priceIQD,
                priceUSD = request.priceUSD,
                paidIQD = request.paidIQD,
                paidUSD = request.paidUSD,
                doctorId = request.doctorId,
                notes = request.notes,
                type = request.type,
                detailsJson = Json.encodeToString(JsonElement.serializer(), request.details),
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, created.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findSessionInClinic(sessions, clinicId)
            val request = call.receive<CosmeticSessionRequest>()
            val updated = sessions.updateSession(existing.id) {
                it.copy(
                    patientId = request.patientId,
                    patientName = request.patientName,
                    date = request.date,
                    priceIQD = request.priceIQD,
                    priceUSD = request.priceUSD,
                    paidIQD = request.paidIQD,
                    paidUSD = request.paidUSD,
                    doctorId = request.doctorId,
                    notes = request.notes,
                    type = request.type,
                    detailsJson = Json.encodeToString(JsonElement.serializer(), request.details),
                )
            }
            call.respond(updated.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/cosmetic-packages") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(packages.listPackages(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CosmeticPackageRequest>()
            val created = packages.createPackage(
                clinicId = clinicId,
                patientId = request.patientId,
                name = request.name,
                type = request.type,
                totalSessions = request.totalSessions,
                usedSessions = request.usedSessions,
                totalPriceIQD = request.totalPriceIQD,
                totalPriceUSD = request.totalPriceUSD,
                purchaseDate = request.purchaseDate,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, created.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findPackageInClinic(packages, clinicId)
            val request = call.receive<CosmeticPackageRequest>()
            val updated = packages.updatePackage(existing.id) {
                it.copy(
                    name = request.name,
                    type = request.type,
                    totalSessions = request.totalSessions,
                    usedSessions = request.usedSessions,
                    totalPriceIQD = request.totalPriceIQD,
                    totalPriceUSD = request.totalPriceUSD,
                    purchaseDate = request.purchaseDate,
                )
            }
            call.respond(updated.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/cosmetic-catalog") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(catalog.listServices(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CosmeticCatalogServiceRequest>()
            val created = catalog.createService(
                clinicId = clinicId,
                name = request.name,
                type = request.type,
                price = request.price,
                cost = request.cost,
                doctorPercentage = request.doctorPercentage,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, created.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findCatalogServiceInClinic(catalog, clinicId)
            val request = call.receive<CosmeticCatalogServiceRequest>()
            val updated = catalog.updateService(existing.id) {
                it.copy(
                    name = request.name,
                    type = request.type,
                    price = request.price,
                    cost = request.cost,
                    doctorPercentage = request.doctorPercentage,
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findCatalogServiceInClinic(catalog, clinicId)
            catalog.deleteService(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/cosmetic-settings") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val found = settings.getSettings(clinicId)
            if (found == null) {
                call.respond(HttpStatusCode.NoContent)
            } else {
                call.respond(found.toResponse())
            }
        }
        put {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_COSMETIC)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CosmeticSettingsRequest>()
            val updated = settings.upsertSettings(
                clinicId = clinicId,
                exchangeRate = request.exchangeRate,
                detailsJson = Json.encodeToString(JsonElement.serializer(), request.details),
            )
            call.respond(updated.toResponse())
        }
    }
}

private suspend fun ApplicationCall.findSessionInClinic(sessions: CosmeticSessionService, clinicId: String): CosmeticSessionModel {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing cosmetic session id")
    val session = sessions.getSession(id)
    if (session.clinicId != clinicId) throw AppException.NotFound(code = "COSMETIC_SESSION_NOT_FOUND", message = "Cosmetic session not found")
    return session
}

private suspend fun ApplicationCall.findPackageInClinic(packages: CosmeticPackageService, clinicId: String): CosmeticPackageModel {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing cosmetic package id")
    val pkg = packages.getPackage(id)
    if (pkg.clinicId != clinicId) throw AppException.NotFound(code = "COSMETIC_PACKAGE_NOT_FOUND", message = "Cosmetic package not found")
    return pkg
}

private suspend fun ApplicationCall.findCatalogServiceInClinic(
    catalog: CosmeticCatalogServiceService,
    clinicId: String,
): CosmeticCatalogServiceModel {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing cosmetic catalog service id")
    val service = catalog.getService(id)
    if (service.clinicId != clinicId) {
        throw AppException.NotFound(code = "COSMETIC_CATALOG_SERVICE_NOT_FOUND", message = "Cosmetic catalog service not found")
    }
    return service
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun CosmeticSessionModel.toResponse() = CosmeticSessionResponse(
    id = id, clinicId = clinicId, patientId = patientId, patientName = patientName, date = date,
    priceIQD = priceIQD, priceUSD = priceUSD, paidIQD = paidIQD, paidUSD = paidUSD, doctorId = doctorId,
    notes = notes, type = type, details = Json.parseToJsonElement(detailsJson), createdAt = createdAt, updatedAt = updatedAt,
)

private fun CosmeticPackageModel.toResponse() = CosmeticPackageResponse(
    id = id, clinicId = clinicId, patientId = patientId, name = name, type = type,
    totalSessions = totalSessions, usedSessions = usedSessions, totalPriceIQD = totalPriceIQD,
    totalPriceUSD = totalPriceUSD, purchaseDate = purchaseDate,
)

private fun CosmeticCatalogServiceModel.toResponse() = CosmeticCatalogServiceResponse(
    id = id, clinicId = clinicId, name = name, type = type, price = price, cost = cost, doctorPercentage = doctorPercentage,
)

private fun com.clinicsystem.cosmetic.CosmeticSettings.toResponse() = CosmeticSettingsResponse(
    clinicId = clinicId, exchangeRate = exchangeRate, details = Json.parseToJsonElement(detailsJson),
)
