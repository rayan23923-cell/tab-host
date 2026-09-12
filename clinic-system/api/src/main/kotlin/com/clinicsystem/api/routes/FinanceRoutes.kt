package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.CostEntryRequest
import com.clinicsystem.api.dto.CostEntryResponse
import com.clinicsystem.api.dto.ExpenseEntryRequest
import com.clinicsystem.api.dto.ExpenseEntryResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.finance.CostEntry
import com.clinicsystem.finance.CostEntryService
import com.clinicsystem.finance.ExpenseEntry
import com.clinicsystem.finance.ExpenseEntryService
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
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json

/** Matches the Flutter client's own `cost` permission group — covers both revenue (Cost) and
 * expenditure (Expense) records, exactly as the client's own permission model treats them. */
private const val PERMISSION_FINANCE = "cost"

fun Route.financeRoutes(
    costs: CostEntryService,
    expenses: ExpenseEntryService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/costs") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(costs.listCostEntries(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CostEntryRequest>()
            val entry = costs.createCostEntry(
                clinicId = clinicId,
                patientId = request.patientId,
                serviceName = request.serviceName,
                totalAmount = request.totalAmount,
                paidAmount = request.paidAmount,
                date = request.date,
                department = request.department,
                doctorId = request.doctorId,
                technicianId = request.technicianId,
                isDevice = request.isDevice,
                isMaterial = request.isMaterial,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, entry.toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findCostEntryInClinic(costs, clinicId)
            val request = call.receive<CostEntryRequest>()
            val updated = costs.updateCostEntry(existing.id) {
                it.copy(
                    patientId = request.patientId,
                    serviceName = request.serviceName,
                    totalAmount = request.totalAmount,
                    paidAmount = request.paidAmount,
                    date = request.date,
                    department = request.department,
                    doctorId = request.doctorId,
                    technicianId = request.technicianId,
                    isDevice = request.isDevice,
                    isMaterial = request.isMaterial,
                )
            }
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findCostEntryInClinic(costs, clinicId)
            costs.deleteCostEntry(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/expenses") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(expenses.listExpenseEntries(clinicId).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<ExpenseEntryRequest>()
            val entry = expenses.createExpenseEntry(
                clinicId = clinicId,
                description = request.description,
                amount = request.amount,
                date = request.date,
                category = request.category,
                paymentMethod = request.paymentMethod,
                notes = request.notes,
                attachmentPathsJson = Json.encodeToString(ListSerializer(String.serializer()), request.attachmentPaths),
                department = request.department,
                staffId = request.staffId,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, entry.toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findExpenseEntryInClinic(expenses, clinicId)
            val request = call.receive<ExpenseEntryRequest>()
            val updated = expenses.updateExpenseEntry(existing.id) {
                it.copy(
                    description = request.description,
                    amount = request.amount,
                    date = request.date,
                    category = request.category,
                    paymentMethod = request.paymentMethod,
                    notes = request.notes,
                    attachmentPathsJson = Json.encodeToString(ListSerializer(String.serializer()), request.attachmentPaths),
                    department = request.department,
                    staffId = request.staffId,
                )
            }
            call.respond(updated.toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_FINANCE)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findExpenseEntryInClinic(expenses, clinicId)
            expenses.deleteExpenseEntry(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findCostEntryInClinic(costs: CostEntryService, clinicId: String): CostEntry {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing cost entry id")
    val entry = costs.getCostEntry(id)
    if (entry.clinicId != clinicId) throw AppException.NotFound(code = "COST_NOT_FOUND", message = "Cost entry not found")
    return entry
}

private suspend fun ApplicationCall.findExpenseEntryInClinic(expenses: ExpenseEntryService, clinicId: String): ExpenseEntry {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing expense id")
    val entry = expenses.getExpenseEntry(id)
    if (entry.clinicId != clinicId) throw AppException.NotFound(code = "EXPENSE_NOT_FOUND", message = "Expense not found")
    return entry
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun CostEntry.toResponse() = CostEntryResponse(
    id = id,
    clinicId = clinicId,
    patientId = patientId,
    serviceName = serviceName,
    totalAmount = totalAmount,
    paidAmount = paidAmount,
    date = date,
    department = department,
    doctorId = doctorId,
    technicianId = technicianId,
    isDevice = isDevice,
    isMaterial = isMaterial,
    createdAt = createdAt,
    updatedAt = updatedAt,
)

private fun ExpenseEntry.toResponse() = ExpenseEntryResponse(
    id = id,
    clinicId = clinicId,
    description = description,
    amount = amount,
    date = date,
    category = category,
    paymentMethod = paymentMethod,
    notes = notes,
    attachmentPaths = Json.decodeFromString(ListSerializer(String.serializer()), attachmentPathsJson),
    department = department,
    staffId = staffId,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
