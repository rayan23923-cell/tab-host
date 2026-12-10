package com.clinicsystem.api.routes

import com.clinicsystem.api.realtime.notifyNewRequest
import com.clinicsystem.api.realtime.notifyResultReady
import com.clinicsystem.api.dto.CreateXRayRequestRequest
import com.clinicsystem.api.dto.UpdateXRayRequestRequest
import com.clinicsystem.api.dto.XRayRequestResponse
import com.clinicsystem.api.dto.XRayTypeRequest
import com.clinicsystem.api.dto.XRayTypeResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.xray.XRayRequest
import com.clinicsystem.xray.XRayRequestService
import com.clinicsystem.xray.XRayType
import com.clinicsystem.xray.XRayTypeService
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
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Matches the Flutter client's own `x_ray` permission group. */
private const val PERMISSION_XRAY = "x_ray"

private val intListSerializer = ListSerializer(Int.serializer())
private val stringListSerializer = ListSerializer(String.serializer())

fun Route.xrayRoutes(
    types: XRayTypeService,
    requests: XRayRequestService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/xray-types") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(types.listTypes(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<XRayTypeRequest>()
            val type = types.createType(
                clinicId = clinicId,
                name = request.name,
                category = request.category,
                modality = request.modality,
                basePrice = request.basePrice,
                reportPrice = request.reportPrice,
                extraJson = Json.encodeToString(JsonElement.serializer(), request.extra),
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, type.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTypeInClinic(types, clinicId)
            val request = call.receive<XRayTypeRequest>()
            val updated = types.updateType(existing.id) {
                it.copy(
                    name = request.name,
                    category = request.category,
                    modality = request.modality,
                    basePrice = request.basePrice,
                    reportPrice = request.reportPrice,
                    extraJson = Json.encodeToString(JsonElement.serializer(), request.extra),
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTypeInClinic(types, clinicId)
            types.deleteType(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/xray-requests") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(requests.listRequests(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateXRayRequestRequest>()
            val created = requests.createRequest(
                clinicId = clinicId,
                patientId = request.patientId,
                patientName = request.patientName,
                xrayTypeId = request.xrayTypeId,
                xrayTypeName = request.xrayTypeName,
                category = request.category,
                modality = request.modality,
                side = request.side,
                teethJson = request.teeth?.let { Json.encodeToString(intListSerializer, it) },
                arch = request.arch,
                notes = request.notes,
                date = request.date,
                withReport = request.withReport,
                totalPrice = request.totalPrice,
                basePrice = request.basePrice,
                discount = request.discount,
                requestedByDoctorId = request.requestedByDoctorId,
                requestedByDoctorName = request.requestedByDoctorName,
                id = request.id,
            )
            notifyNewRequest(clinicId, "xray_request", "طلب أشعة جديد", created.patientName, caller.id)
            call.respond(HttpStatusCode.Created, created.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findRequestInClinic(requests, clinicId)
            val request = call.receive<UpdateXRayRequestRequest>()
            val now = java.time.Instant.now().toString()
            val updated = requests.updateRequest(existing.id) {
                it.copy(
                    status = request.status,
                    resultFilePathsJson = request.resultFilePaths?.let { paths -> Json.encodeToString(stringListSerializer, paths) },
                    technicianNotes = request.technicianNotes,
                    notes = request.notes,
                    teethJson = request.teeth?.let { teeth -> Json.encodeToString(intListSerializer, teeth) },
                    side = request.side,
                    arch = request.arch,
                    withReport = request.withReport,
                    totalPrice = request.totalPrice ?: it.totalPrice,
                    basePrice = request.basePrice ?: it.basePrice,
                    discount = request.discount,
                    isManualSend = request.isManualSend,
                    sentToAccountant = request.sentToAccountant,
                    sentToAccountantDate = if (request.sentToAccountant) (it.sentToAccountantDate ?: now) else it.sentToAccountantDate,
                    paymentStatus = request.paymentStatus,
                    paidAmount = request.paidAmount,
                    manualSendNotes = request.manualSendNotes,
                )
            }
            notifyResultReady(clinicId, "نتيجة الأشعة جاهزة", updated.patientName, existing.status, updated.status, updated.requestedByDoctorId, caller.id)
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_XRAY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findRequestInClinic(requests, clinicId)
            requests.deleteRequest(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findTypeInClinic(types: XRayTypeService, clinicId: String): XRayType {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing X-ray type id")
    val type = types.getType(id)
    if (type.clinicId != clinicId) throw AppException.NotFound(code = "XRAY_TYPE_NOT_FOUND", message = "X-ray type not found")
    return type
}

private suspend fun ApplicationCall.findRequestInClinic(requests: XRayRequestService, clinicId: String): XRayRequest {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing X-ray request id")
    val request = requests.getRequest(id)
    if (request.clinicId != clinicId) throw AppException.NotFound(code = "XRAY_REQUEST_NOT_FOUND", message = "X-ray request not found")
    return request
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun XRayType.toResponse() = XRayTypeResponse(
    id = id, clinicId = clinicId, name = name, category = category, modality = modality,
    basePrice = basePrice, reportPrice = reportPrice, extra = Json.parseToJsonElement(extraJson),
)

private fun XRayRequest.toResponse() = XRayRequestResponse(
    id = id, clinicId = clinicId, patientId = patientId, patientName = patientName,
    xrayTypeId = xrayTypeId, xrayTypeName = xrayTypeName, category = category, modality = modality,
    side = side, teeth = teethJson?.let { Json.decodeFromString(intListSerializer, it) }, arch = arch,
    notes = notes, status = status, date = date, sentToAccountantDate = sentToAccountantDate,
    resultFilePaths = resultFilePathsJson?.let { Json.decodeFromString(stringListSerializer, it) },
    technicianNotes = technicianNotes, withReport = withReport, totalPrice = totalPrice, basePrice = basePrice,
    discount = discount, requestedByDoctorId = requestedByDoctorId, requestedByDoctorName = requestedByDoctorName,
    isManualSend = isManualSend, sentToAccountant = sentToAccountant, paymentStatus = paymentStatus,
    paidAmount = paidAmount, manualSendNotes = manualSendNotes, createdAt = createdAt, updatedAt = updatedAt,
)
