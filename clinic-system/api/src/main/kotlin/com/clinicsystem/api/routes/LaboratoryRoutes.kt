package com.clinicsystem.api.routes

import com.clinicsystem.api.realtime.notifyNewRequest
import com.clinicsystem.api.realtime.notifyResultReady
import com.clinicsystem.api.dto.CreateLabRequestRequest
import com.clinicsystem.api.dto.LabGroupRequest
import com.clinicsystem.api.dto.LabGroupResponse
import com.clinicsystem.api.dto.LabRequestResponse
import com.clinicsystem.api.dto.LabTestRequest
import com.clinicsystem.api.dto.LabTestResponse
import com.clinicsystem.api.dto.UpdateLabRequestRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.laboratory.LabGroup
import com.clinicsystem.laboratory.LabGroupService
import com.clinicsystem.laboratory.LabRequest
import com.clinicsystem.laboratory.LabRequestService
import com.clinicsystem.laboratory.LabTest
import com.clinicsystem.laboratory.LabTestService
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

/** Matches the Flutter client's own `laboratory` permission group. */
private const val PERMISSION_LAB = "laboratory"

private val stringListSerializer = ListSerializer(String.serializer())

fun Route.laboratoryRoutes(
    tests: LabTestService,
    groups: LabGroupService,
    requests: LabRequestService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/lab-tests") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(tests.listTests(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<LabTestRequest>()
            val test = tests.createTest(
                clinicId = clinicId,
                name = request.name,
                department = request.department,
                category = request.category,
                sampleType = request.sampleType,
                unit = request.unit,
                normalRange = request.normalRange,
                price = request.price,
                inputType = request.inputType,
                extraJson = Json.encodeToString(JsonElement.serializer(), request.extra),
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, test.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTestInClinic(tests, clinicId)
            val request = call.receive<LabTestRequest>()
            val updated = tests.updateTest(existing.id) {
                it.copy(
                    name = request.name,
                    department = request.department,
                    category = request.category,
                    sampleType = request.sampleType,
                    unit = request.unit,
                    normalRange = request.normalRange,
                    price = request.price,
                    inputType = request.inputType,
                    extraJson = Json.encodeToString(JsonElement.serializer(), request.extra),
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTestInClinic(tests, clinicId)
            tests.deleteTest(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/lab-groups") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(groups.listGroups(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<LabGroupRequest>()
            val group = groups.createGroup(
                clinicId = clinicId,
                name = request.name,
                type = request.type,
                price = request.price,
                description = request.description,
                testIdsJson = Json.encodeToString(stringListSerializer, request.testIds),
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, group.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findGroupInClinic(groups, clinicId)
            val request = call.receive<LabGroupRequest>()
            val updated = groups.updateGroup(existing.id) {
                it.copy(
                    name = request.name,
                    type = request.type,
                    price = request.price,
                    description = request.description,
                    testIdsJson = Json.encodeToString(stringListSerializer, request.testIds),
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findGroupInClinic(groups, clinicId)
            groups.deleteGroup(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/lab-requests") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(requests.listRequests(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateLabRequestRequest>()
            val created = requests.createRequest(
                clinicId = clinicId,
                patientId = request.patientId,
                patientName = request.patientName,
                testIdsJson = Json.encodeToString(stringListSerializer, request.testIds),
                groupId = request.groupId,
                groupName = request.groupName,
                type = request.type,
                date = request.date,
                requestedByDoctorId = request.requestedByDoctorId,
                requestedByDoctorName = request.requestedByDoctorName,
                basePrice = request.basePrice,
                totalPrice = request.totalPrice,
                discount = request.discount,
                id = request.id,
            )
            notifyNewRequest(clinicId, "lab_request", "طلب تحليل جديد", created.patientName, caller.id)
            call.respond(HttpStatusCode.Created, created.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findRequestInClinic(requests, clinicId)
            val request = call.receive<UpdateLabRequestRequest>()
            val now = java.time.Instant.now().toString()
            val updated = requests.updateRequest(existing.id) {
                it.copy(
                    status = request.status,
                    resultsJson = Json.encodeToString(JsonElement.serializer(), request.results),
                    technicianNotes = request.technicianNotes,
                    sampleType = request.sampleType,
                    sentToAccountant = request.sentToAccountant,
                    sentToAccountantDate = if (request.sentToAccountant) (it.sentToAccountantDate ?: now) else it.sentToAccountantDate,
                    paymentStatus = request.paymentStatus,
                    paidAmount = request.paidAmount,
                    totalPrice = request.totalPrice ?: it.totalPrice,
                )
            }
            notifyResultReady(clinicId, "نتيجة التحليل جاهزة", updated.patientName, existing.status, updated.status, updated.requestedByDoctorId, caller.id)
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_LAB)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findRequestInClinic(requests, clinicId)
            requests.deleteRequest(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findTestInClinic(tests: LabTestService, clinicId: String): LabTest {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing lab test id")
    val test = tests.getTest(id)
    if (test.clinicId != clinicId) throw AppException.NotFound(code = "LAB_TEST_NOT_FOUND", message = "Lab test not found")
    return test
}

private suspend fun ApplicationCall.findGroupInClinic(groups: LabGroupService, clinicId: String): LabGroup {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing lab group id")
    val group = groups.getGroup(id)
    if (group.clinicId != clinicId) throw AppException.NotFound(code = "LAB_GROUP_NOT_FOUND", message = "Lab group not found")
    return group
}

private suspend fun ApplicationCall.findRequestInClinic(requests: LabRequestService, clinicId: String): LabRequest {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing lab request id")
    val request = requests.getRequest(id)
    if (request.clinicId != clinicId) throw AppException.NotFound(code = "LAB_REQUEST_NOT_FOUND", message = "Lab request not found")
    return request
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun LabTest.toResponse() = LabTestResponse(
    id = id, clinicId = clinicId, name = name, department = department, category = category,
    sampleType = sampleType, unit = unit, normalRange = normalRange, price = price, inputType = inputType,
    extra = Json.parseToJsonElement(extraJson),
)

private fun LabGroup.toResponse() = LabGroupResponse(
    id = id, clinicId = clinicId, name = name, type = type, price = price, description = description,
    testIds = Json.decodeFromString(stringListSerializer, testIdsJson),
)

private fun LabRequest.toResponse() = LabRequestResponse(
    id = id, clinicId = clinicId, patientId = patientId, patientName = patientName,
    testIds = Json.decodeFromString(stringListSerializer, testIdsJson),
    groupId = groupId, groupName = groupName, type = type, status = status, date = date,
    sentToAccountantDate = sentToAccountantDate, technicianNotes = technicianNotes, sampleType = sampleType,
    results = Json.parseToJsonElement(resultsJson), totalPrice = totalPrice, basePrice = basePrice, discount = discount,
    requestedByDoctorId = requestedByDoctorId, requestedByDoctorName = requestedByDoctorName,
    sentToAccountant = sentToAccountant, paymentStatus = paymentStatus, paidAmount = paidAmount,
    createdAt = createdAt, updatedAt = updatedAt,
)
