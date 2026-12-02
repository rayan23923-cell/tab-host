package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyShiftCloseRequest
import com.clinicsystem.api.dto.PharmacyShiftOpenRequest
import com.clinicsystem.api.dto.PharmacyShiftResponse
import com.clinicsystem.api.dto.PharmacyShiftSummaryResponse
import com.clinicsystem.api.dto.PharmacyStatementEntryResponse
import com.clinicsystem.api.dto.PharmacySupplierBalanceResponse
import com.clinicsystem.api.dto.PharmacySupplierPaymentRequest
import com.clinicsystem.api.dto.PharmacySupplierPaymentResponse
import com.clinicsystem.api.dto.PharmacySupplierStatementResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacySettingsService
import com.clinicsystem.pharmacy.PharmacyShift
import com.clinicsystem.api.dto.PharmacyLoyaltyEntryResponse
import com.clinicsystem.pharmacy.PharmacyShiftService
import com.clinicsystem.pharmacy.PharmacySupplierAccountService
import com.clinicsystem.pharmacy.SupplierBalance
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route

/** Supplier accounts (credit purchases and payments) and the cash drawer's shifts. */
fun Route.pharmacyAccountRoutes(
    suppliers: PharmacySupplierAccountService,
    shifts: PharmacyShiftService,
    settings: PharmacySettingsService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    suspend fun ApplicationCall.authorized(): Pair<ClinicUser, String> {
        val caller = requirePermission(jwtService, clinicUsers, "pharmacy")
        val clinicId = pharmacyClinicId()
        requireClinicAccess(caller, clinicId)
        return caller to clinicId
    }

    fun ApplicationCall.param(name: String): String =
        parameters[name] ?: throw AppException.Validation("MISSING_ID", "Missing $name")

    route("/api/v1/clinics/{clinicId}/pharmacy-supplier-accounts") {
        get {
            val (_, clinicId) = call.authorized()
            call.respond(suppliers.list(clinicId).map { it.toResponse() })
        }
        get("/{supplierId}/statement") {
            val (_, clinicId) = call.authorized()
            val s = suppliers.statement(clinicId, call.param("supplierId"))
            call.respond(
                PharmacySupplierStatementResponse(
                    supplier = s.supplier.toResponse(),
                    entries = s.entries.map { PharmacyStatementEntryResponse(it.type, it.id, it.date, it.amount, it.invoiceNumber, it.note) },
                ),
            )
        }
        post("/{supplierId}/payments") {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacySupplierPaymentRequest>()
            val p = suppliers.addPayment(clinicId, caller.toActor(), call.param("supplierId"), r.amount, r.method, r.note, r.id)
            call.respond(HttpStatusCode.Created, PharmacySupplierPaymentResponse(p.id, p.supplierId, p.amount, p.method, p.note, p.userName, p.createdAt))
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-settings") {
        get {
            val (_, clinicId) = call.authorized()
            call.respond(settings.all(clinicId))
        }
        put {
            val (_, clinicId) = call.authorized()
            val body = call.receive<Map<String, String?>>()
            call.respond(settings.save(clinicId, body))
        }
    }

    get("/api/v1/clinics/{clinicId}/pharmacy-customers/{customerId}/points") {
        val (_, clinicId) = call.authorized()
        call.respond(settings.loyaltyHistory(clinicId, call.param("customerId")).map { PharmacyLoyaltyEntryResponse(it.id, it.points, it.referenceId, it.note, it.createdAt) })
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-shifts") {
        get {
            val (_, clinicId) = call.authorized()
            val limit = call.request.queryParameters["limit"]?.toIntOrNull() ?: 60
            call.respond(shifts.list(clinicId, limit).map { it.toResponse() })
        }
        get("/current") {
            val (_, clinicId) = call.authorized()
            val current = shifts.current(clinicId)
            if (current == null) call.respond(HttpStatusCode.NoContent) else call.respond(current.toResponse())
        }
        post {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacyShiftOpenRequest>()
            call.respond(HttpStatusCode.Created, shifts.open(clinicId, caller.toActor(), r.openingCash, r.id).toResponse())
        }
        post("/{shiftId}/close") {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacyShiftCloseRequest>()
            call.respond(shifts.close(clinicId, caller.toActor(), call.param("shiftId"), r.countedCash, r.notes).toResponse())
        }
    }
}

private fun SupplierBalance.toResponse() = PharmacySupplierBalanceResponse(supplierId, name, phone, balance, creditPurchases, paid, lastActivity)

private fun PharmacyShift.toResponse() = PharmacyShiftResponse(
    id = id, openedAt = openedAt, openedBy = openedBy, openingCash = openingCash, closedAt = closedAt, closedBy = closedBy,
    countedCash = countedCash, expectedCash = expectedCash, difference = difference, notes = notes,
    summary = with(summary) {
        PharmacyShiftSummaryResponse(
            salesCount, cashSales, cardSales, creditSales, cashReturns, otherReturns, customerPayments,
            supplierPaymentsCash, cashPurchases, expectedCash,
        )
    },
)
