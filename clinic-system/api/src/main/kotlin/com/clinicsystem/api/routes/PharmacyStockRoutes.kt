package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyAllocationResponse
import com.clinicsystem.api.dto.PharmacyBarcodeRequest
import com.clinicsystem.api.dto.PharmacyBatchAdjustRequest
import com.clinicsystem.api.dto.PharmacyBatchResponse
import com.clinicsystem.api.dto.PharmacyBatchUpdateRequest
import com.clinicsystem.api.dto.PharmacyExpiringBatchResponse
import com.clinicsystem.api.dto.PharmacyReceiptRequest
import com.clinicsystem.api.dto.PharmacyCountLineResponse
import com.clinicsystem.api.dto.PharmacyCountRequest
import com.clinicsystem.api.dto.PharmacyCountResponse
import com.clinicsystem.api.dto.PharmacyRepriceRequest
import com.clinicsystem.api.dto.PharmacySupplierReturnRequest
import com.clinicsystem.pharmacy.CountLine
import com.clinicsystem.pharmacy.SupplierReturnLine
import com.clinicsystem.api.dto.PharmacyReturnRequest
import com.clinicsystem.api.dto.PharmacySaleRequest
import com.clinicsystem.api.dto.PharmacySalesSummaryResponse
import com.clinicsystem.api.dto.PharmacyStockMovementResponse
import com.clinicsystem.api.dto.PharmacyStockOperationResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyBatch
import com.clinicsystem.pharmacy.PharmacyDrugService
import com.clinicsystem.pharmacy.PharmacyStockMovement
import com.clinicsystem.pharmacy.PharmacyStockService
import com.clinicsystem.pharmacy.ReceiveLine
import com.clinicsystem.pharmacy.ReturnLine
import com.clinicsystem.pharmacy.SaleLine
import com.clinicsystem.pharmacy.StockOperationResult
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

private const val PERMISSION_PHARMACY = "pharmacy"

/**
 * Batch-level stock: receiving deliveries, selling (FEFO), returns, count corrections and
 * disposal, barcode lookup and reports. Every stock change is recorded as a movement.
 */
fun Route.pharmacyStockRoutes(
    drugs: PharmacyDrugService,
    stock: PharmacyStockService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    suspend fun ApplicationCall.authorized(): Pair<ClinicUser, String> {
        val caller = requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
        val clinicId = pharmacyClinicId()
        requireClinicAccess(caller, clinicId)
        return caller to clinicId
    }

    suspend fun StockOperationResult.toResponse(): PharmacyStockOperationResponse = toOperationResponse(drugs)

    route("/api/v1/clinics/{clinicId}/pharmacy-batches") {
        get {
            val (_, clinicId) = call.authorized()
            val drugId = call.request.queryParameters["drugId"]
            val includeEmpty = call.request.queryParameters["includeEmpty"] == "true"
            call.respond(stock.listBatches(clinicId, drugId, includeEmpty).map { it.toResponse() })
        }
        get("/expiring") {
            val (_, clinicId) = call.authorized()
            val days = call.request.queryParameters["days"]?.toIntOrNull() ?: 90
            call.respond(stock.expiringBatches(clinicId, days).map { PharmacyExpiringBatchResponse(it.batch.toResponse(), it.drugName) })
        }
        put("/{batchId}") {
            val (_, clinicId) = call.authorized()
            val request = call.receive<PharmacyBatchUpdateRequest>()
            val batch = stock.updateBatchDetails(clinicId, call.batchId(), request.batchNumber, request.expiryDate, request.purchasePrice)
            call.respond(batch.toResponse())
        }
        post("/{batchId}/adjust") {
            val (caller, clinicId) = call.authorized()
            val request = call.receive<PharmacyBatchAdjustRequest>()
            val batch = stock.adjustBatch(clinicId, caller.toActor(), call.batchId(), request.type, request.newQuantity, request.reason)
            call.respond(batch.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-receipts") {
        post {
            val (caller, clinicId) = call.authorized()
            val request = call.receive<PharmacyReceiptRequest>()
            val result = stock.receive(
                clinicId = clinicId,
                actor = caller.toActor(),
                lines = request.items.map { ReceiveLine(it.drugId, it.batchNumber, it.expiryDate, it.quantity, it.purchasePrice, it.sellingPrice, it.unitPrice) },
                supplierId = request.supplierId,
                invoiceNumber = request.invoiceNumber,
                date = request.date,
                id = request.id,
                paymentMethod = request.paymentMethod,
            )
            call.respond(if (result.duplicate) HttpStatusCode.OK else HttpStatusCode.Created, result.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-sales") {
        post {
            val (caller, clinicId) = call.authorized()
            val request = call.receive<PharmacySaleRequest>()
            val result = stock.sell(
                clinicId = clinicId,
                actor = caller.toActor(),
                lines = request.items.map { SaleLine(it.drugId, it.quantity, it.unitPrice, it.name, it.itemType, it.unitCost, it.barcode) },
                discount = request.discount,
                paymentMethod = request.paymentMethod,
                customerName = request.customerName,
                patientId = request.patientId,
                prescriptionId = request.prescriptionId,
                date = request.date,
                allowShortfall = request.allowShortfall,
                id = request.id,
                customerId = request.customerId,
                paidNow = request.paidNow,
                redeemPoints = request.redeemPoints,
            )
            call.respond(if (result.duplicate) HttpStatusCode.OK else HttpStatusCode.Created, result.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-returns") {
        post {
            val (caller, clinicId) = call.authorized()
            val request = call.receive<PharmacyReturnRequest>()
            val result = stock.returnSale(
                clinicId = clinicId,
                actor = caller.toActor(),
                saleId = request.saleId,
                lines = request.items.map { ReturnLine(it.drugId, it.quantity) },
                reason = request.reason,
                id = request.id,
            )
            call.respond(if (result.duplicate) HttpStatusCode.OK else HttpStatusCode.Created, result.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-stock-counts") {
        post {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacyCountRequest>()
            val results = stock.countStock(clinicId, caller.toActor(), r.id, r.lines.map { CountLine(it.drugId, it.counted) }, r.note)
            call.respond(
                PharmacyCountResponse(
                    lines = results.map { PharmacyCountLineResponse(it.drugId, it.drugName, it.before, it.after, it.difference) },
                    drugs = results.mapNotNull { res -> runCatching { drugs.getDrug(res.drugId) }.getOrNull()?.toResponse() },
                ),
            )
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-supplier-returns") {
        post {
            val (caller, clinicId) = call.authorized()
            val r = call.receive<PharmacySupplierReturnRequest>()
            val result = stock.returnToSupplier(clinicId, caller.toActor(), r.supplierId, r.items.map { SupplierReturnLine(it.batchId, it.quantity) }, r.reason, r.id)
            call.respond(if (result.duplicate) HttpStatusCode.OK else HttpStatusCode.Created, result.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-reprice") {
        post {
            val (_, clinicId) = call.authorized()
            val r = call.receive<PharmacyRepriceRequest>()
            call.respond(stock.reprice(clinicId, r.drugIds, r.percent, r.roundTo).map { it.toResponse() })
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-movements") {
        get {
            val (_, clinicId) = call.authorized()
            val drugId = call.request.queryParameters["drugId"]
            val limit = call.request.queryParameters["limit"]?.toIntOrNull() ?: 200
            call.respond(stock.listMovements(clinicId, drugId, limit).map { it.toResponse() })
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-barcodes") {
        get("/{barcode}") {
            val (_, clinicId) = call.authorized()
            val code = call.parameters["barcode"] ?: throw AppException.Validation("MISSING_BARCODE", "Missing barcode")
            val drug = stock.findDrugByBarcode(clinicId, code)
                ?: throw AppException.NotFound("PHARMACY_BARCODE_NOT_FOUND", "No drug has this barcode")
            call.respond(drug.toResponse())
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-drugs/{id}/barcodes") {
        get {
            val (_, clinicId) = call.authorized()
            val drug = call.findDrugInClinic(drugs, clinicId)
            call.respond(stock.listBarcodes(clinicId, drug.id))
        }
        post {
            val (_, clinicId) = call.authorized()
            val drug = call.findDrugInClinic(drugs, clinicId)
            val request = call.receive<PharmacyBarcodeRequest>()
            stock.addBarcode(clinicId, drug.id, request.barcode)
            call.respond(HttpStatusCode.Created, stock.listBarcodes(clinicId, drug.id))
        }
        delete("/{barcode}") {
            val (_, clinicId) = call.authorized()
            val drug = call.findDrugInClinic(drugs, clinicId)
            stock.removeBarcode(clinicId, drug.id, call.parameters["barcode"] ?: "")
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-reports") {
        get("/summary") {
            val (_, clinicId) = call.authorized()
            val s = stock.salesSummary(clinicId, call.request.queryParameters["from"], call.request.queryParameters["to"])
            call.respond(
                PharmacySalesSummaryResponse(
                    salesCount = s.salesCount, salesTotal = s.salesTotal, discountTotal = s.discountTotal,
                    costTotal = s.costTotal, returnsCount = s.returnsCount, returnsTotal = s.returnsTotal,
                    netSales = s.netSales, grossProfit = s.netSales - s.costTotal,
                    purchasesTotal = s.purchasesTotal, disposedCost = s.disposedCost,
                ),
            )
        }
    }
}

private fun ApplicationCall.batchId(): String =
    parameters["batchId"] ?: throw AppException.Validation("MISSING_ID", "Missing batch id")

private fun PharmacyBatch.toResponse() = PharmacyBatchResponse(
    id = id, drugId = drugId, batchNumber = batchNumber, expiryDate = expiryDate, quantity = quantity,
    initialQuantity = initialQuantity, purchasePrice = purchasePrice, supplierId = supplierId,
    invoiceNumber = invoiceNumber, receivedAt = receivedAt, isExpired = isExpired(),
)

private fun PharmacyStockMovement.toResponse() = PharmacyStockMovementResponse(
    id = id, drugId = drugId, batchId = batchId, type = type, quantityDelta = quantityDelta, unitCost = unitCost,
    unitPrice = unitPrice, reason = reason, referenceId = referenceId, userId = userId, userName = userName, createdAt = createdAt,
)

/** The drugs a stock operation touched are sent back with their new totals. */
internal suspend fun StockOperationResult.toOperationResponse(drugs: PharmacyDrugService): PharmacyStockOperationResponse {
    val drugIds = (allocations.map { it.drugId } + shortfalls.keys).toMutableSet()
    // A receipt has no allocations: read the drug ids off its line items.
    Regex("\"drugId\":\"([^\"]+)\"").findAll(transaction.itemsJson).forEach { drugIds += it.groupValues[1] }
    return PharmacyStockOperationResponse(
        transaction = transaction.toResponse(),
        allocations = allocations.map {
            PharmacyAllocationResponse(it.drugId, it.drugName, it.batchId, it.batchNumber, it.expiryDate, it.quantity, it.unitPrice, it.unitCost)
        },
        shortfalls = shortfalls,
        duplicate = duplicate,
        drugs = drugIds.mapNotNull { id -> runCatching { drugs.getDrug(id) }.getOrNull()?.toResponse() },
    )
}
