package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyCustomerPaymentRequest
import com.clinicsystem.api.dto.PharmacyCustomerPaymentResponse
import com.clinicsystem.api.dto.PharmacyCustomerRequest
import com.clinicsystem.api.dto.PharmacyCustomerResponse
import com.clinicsystem.api.dto.PharmacyCustomerStatementResponse
import com.clinicsystem.api.dto.PharmacyStatementEntryResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyCustomer
import com.clinicsystem.pharmacy.PharmacyCustomerService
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

/** Credit ("آجل") customer accounts: list with balances, account statement, payments. */
fun Route.pharmacyCustomerRoutes(
    customers: PharmacyCustomerService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    suspend fun ApplicationCall.authorized(): Pair<ClinicUser, String> {
        val caller = requirePermission(jwtService, clinicUsers, "pharmacy")
        val clinicId = pharmacyClinicId()
        requireClinicAccess(caller, clinicId)
        return caller to clinicId
    }

    fun ApplicationCall.customerId(): String =
        parameters["customerId"] ?: throw AppException.Validation("MISSING_ID", "Missing customer id")

    route("/api/v1/clinics/{clinicId}/pharmacy-customers") {
        get {
            val (_, clinicId) = call.authorized()
            call.respond(customers.list(clinicId).map { it.customer.toResponse(it.balance, it.lastActivity, it.points) })
        }
        post {
            val (_, clinicId) = call.authorized()
            val r = call.receive<PharmacyCustomerRequest>()
            val c = customers.create(clinicId, r.name, r.phone, r.notes, r.creditLimit, r.id)
            call.respond(HttpStatusCode.Created, c.toResponse(0.0, null))
        }
        put("/{customerId}") {
            val (_, clinicId) = call.authorized()
            val r = call.receive<PharmacyCustomerRequest>()
            val c = customers.update(clinicId, call.customerId(), r.name, r.phone, r.notes, r.creditLimit)
            val s = customers.statement(clinicId, c.id)
            call.respond(c.toResponse(s.balance, s.entries.lastOrNull()?.date))
        }
        delete("/{customerId}") {
            val (_, clinicId) = call.authorized()
            customers.delete(clinicId, call.customerId())
            call.respond(HttpStatusCode.NoContent)
        }
        get("/{customerId}/statement") {
            val (_, clinicId) = call.authorized()
            val s = customers.statement(clinicId, call.customerId())
            call.respond(
                PharmacyCustomerStatementResponse(
                    customer = s.customer.toResponse(s.balance, s.entries.lastOrNull()?.date, s.points),
                    entries = s.entries.map { PharmacyStatementEntryResponse(it.type, it.id, it.date, it.amount, it.invoiceNumber, it.note) },
                ),
            )
        }
        post("/{customerId}/payments") {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacyCustomerPaymentRequest>()
            val p = customers.addPayment(clinicId, caller.toActor(), call.customerId(), r.amount, r.note, r.id)
            call.respond(
                HttpStatusCode.Created,
                PharmacyCustomerPaymentResponse(p.id, p.customerId, p.amount, p.note, p.referenceId, p.userName, p.createdAt),
            )
        }
    }
}

private fun PharmacyCustomer.toResponse(balance: Double, lastActivity: String?, points: Int = 0) = PharmacyCustomerResponse(
    id = id, name = name, phone = phone, notes = notes, creditLimit = creditLimit,
    balance = balance, lastActivity = lastActivity, createdAt = createdAt, points = points,
)
