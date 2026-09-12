package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyDrugRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.PharmacyTransactionRequest
import com.clinicsystem.api.dto.PharmacyTransactionResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyDrug
import com.clinicsystem.pharmacy.PharmacyDrugService
import com.clinicsystem.pharmacy.PharmacyTransaction
import com.clinicsystem.pharmacy.PharmacyTransactionService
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Matches the Flutter client's own `pharmacy` permission group. */
private const val PERMISSION_PHARMACY = "pharmacy"

fun Route.pharmacyRoutes(
    drugs: PharmacyDrugService,
    transactions: PharmacyTransactionService,
    clinicUsers: ClinicUserRepository,
    jwtService: JwtService,
) {
    route("/api/v1/clinics/{clinicId}/pharmacy-drugs") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(drugs.listDrugs(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<PharmacyDrugRequest>()
            val drug = drugs.createDrug(
                clinicId = clinicId,
                name = request.name,
                category = request.category,
                formCategory = request.formCategory,
                batchNumber = request.batchNumber,
                expirationDate = request.expirationDate,
                quantity = request.quantity,
                purchasePrice = request.purchasePrice,
                sellingPrice = request.sellingPrice,
                barcode = request.barcode,
                manufacturer = request.manufacturer,
                box = request.box,
                boxPosition = request.boxPosition,
                lowStockThreshold = request.lowStockThreshold,
                imagePath = request.imagePath,
                supplierId = request.supplierId,
                code = request.code,
                strength = request.strength,
                usageAr = request.usageAr,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, drug.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findDrugInClinic(drugs, clinicId)
            val request = call.receive<PharmacyDrugRequest>()
            val updated = drugs.updateDrug(existing.id) {
                it.copy(
                    name = request.name,
                    category = request.category,
                    formCategory = request.formCategory,
                    batchNumber = request.batchNumber,
                    expirationDate = request.expirationDate,
                    quantity = request.quantity,
                    purchasePrice = request.purchasePrice,
                    sellingPrice = request.sellingPrice,
                    barcode = request.barcode,
                    manufacturer = request.manufacturer,
                    box = request.box,
                    boxPosition = request.boxPosition,
                    lowStockThreshold = request.lowStockThreshold,
                    imagePath = request.imagePath,
                    supplierId = request.supplierId,
                    code = request.code,
                    strength = request.strength,
                    usageAr = request.usageAr,
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findDrugInClinic(drugs, clinicId)
            drugs.deleteDrug(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-transactions") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(transactions.listTransactions(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<PharmacyTransactionRequest>()
            val transaction = transactions.createTransaction(
                clinicId = clinicId,
                type = request.type,
                itemsJson = Json.encodeToString(JsonElement.serializer(), request.items),
                totalAmount = request.totalAmount,
                date = request.date,
                customerName = request.customerName,
                handledBy = request.handledBy,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, transaction.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findTransactionInClinic(transactions, clinicId)
            transactions.deleteTransaction(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findDrugInClinic(drugs: PharmacyDrugService, clinicId: String): PharmacyDrug {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing pharmacy drug id")
    val drug = drugs.getDrug(id)
    if (drug.clinicId != clinicId) throw AppException.NotFound(code = "PHARMACY_DRUG_NOT_FOUND", message = "Pharmacy drug not found")
    return drug
}

private suspend fun ApplicationCall.findTransactionInClinic(transactions: PharmacyTransactionService, clinicId: String): PharmacyTransaction {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing pharmacy transaction id")
    val transaction = transactions.getTransaction(id)
    if (transaction.clinicId != clinicId) throw AppException.NotFound(code = "PHARMACY_TRANSACTION_NOT_FOUND", message = "Pharmacy transaction not found")
    return transaction
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun PharmacyDrug.toResponse() = PharmacyDrugResponse(
    id = id, clinicId = clinicId, name = name, category = category, formCategory = formCategory,
    batchNumber = batchNumber, expirationDate = expirationDate, quantity = quantity,
    purchasePrice = purchasePrice, sellingPrice = sellingPrice, barcode = barcode, manufacturer = manufacturer,
    box = box, boxPosition = boxPosition, lowStockThreshold = lowStockThreshold, imagePath = imagePath,
    supplierId = supplierId, code = code, strength = strength, usageAr = usageAr,
)

private fun PharmacyTransaction.toResponse() = PharmacyTransactionResponse(
    id = id, clinicId = clinicId, type = type, items = Json.parseToJsonElement(itemsJson),
    totalAmount = totalAmount, date = date, customerName = customerName, handledBy = handledBy, createdAt = createdAt,
)
