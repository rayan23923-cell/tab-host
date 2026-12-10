package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.PharmacyBoxRequest
import com.clinicsystem.api.dto.PharmacyBoxResponse
import com.clinicsystem.api.dto.PharmacyCategoryRequest
import com.clinicsystem.api.dto.PharmacyCategoryResponse
import com.clinicsystem.api.dto.PharmacyDrugRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.PharmacySupplierRequest
import com.clinicsystem.api.dto.PharmacySupplierResponse
import com.clinicsystem.api.dto.PharmacyTransactionRequest
import com.clinicsystem.api.dto.PharmacyTransactionResponse
import com.clinicsystem.api.dto.RenamePharmacyBoxRequest
import com.clinicsystem.api.dto.RenamePharmacyCategoryRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.pharmacy.PharmacyBox
import com.clinicsystem.pharmacy.PharmacyBoxService
import com.clinicsystem.pharmacy.PharmacyCategory
import com.clinicsystem.pharmacy.PharmacyCategoryService
import com.clinicsystem.pharmacy.PharmacyDrug
import com.clinicsystem.pharmacy.PharmacyDrugService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.pharmacy.PharmacyStockService
import com.clinicsystem.pharmacy.StockActor
import com.clinicsystem.pharmacy.PharmacySupplier
import com.clinicsystem.pharmacy.PharmacySupplierService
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
    suppliers: PharmacySupplierService,
    categories: PharmacyCategoryService,
    boxes: PharmacyBoxService,
    stock: PharmacyStockService,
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
                supplierId = request.supplierId,
                code = request.code,
                strength = request.strength,
                usageAr = request.usageAr,
                id = request.id,
                genericName = request.genericName,
                unitsPerPack = request.unitsPerPack,
                unitName = request.unitName,
                unitPrice = request.unitPrice,
            )
            stock.onDrugCreated(drug, caller.toActor())
            call.respond(HttpStatusCode.Created, drugs.getDrug(drug.id).toResponse())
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
                    // imagePath/imageContentType are deliberately left untouched here — they're
                    // only ever set via the dedicated pharmacyDrugImageRoutes, same as how a
                    // ClinicUser's profileImage survives a plain clinicUserRoutes PUT.
                    supplierId = request.supplierId,
                    code = request.code,
                    strength = request.strength,
                    usageAr = request.usageAr,
                    genericName = request.genericName,
                    unitsPerPack = request.unitsPerPack.coerceAtLeast(1),
                    unitName = request.unitName,
                    unitPrice = request.unitPrice,
                )
            }
            stock.onDrugEdited(existing, updated, caller.toActor())
            call.respond(drugs.getDrug(updated.id).toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findDrugInClinic(drugs, clinicId)
            drugs.deleteDrug(existing.id)
            stock.onDrugDeleted(clinicId, existing.id)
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

    route("/api/v1/clinics/{clinicId}/pharmacy-suppliers") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(suppliers.listSuppliers(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<PharmacySupplierRequest>()
            val supplier = suppliers.createSupplier(
                clinicId = clinicId,
                name = request.name,
                contactNumber = request.contactNumber,
                email = request.email,
                address = request.address,
                notes = request.notes,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, supplier.toResponse())
        }
        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findSupplierInClinic(suppliers, clinicId)
            val request = call.receive<PharmacySupplierRequest>()
            val updated = suppliers.updateSupplier(existing.id) {
                it.copy(
                    name = request.name,
                    contactNumber = request.contactNumber,
                    email = request.email,
                    address = request.address,
                    notes = request.notes,
                )
            }
            call.respond(updated.toResponse())
        }
        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findSupplierInClinic(suppliers, clinicId)
            suppliers.deleteSupplier(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-categories") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val type = call.categoryType()
            call.respond(categories.listCategories(clinicId, type).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<PharmacyCategoryRequest>()
            val category = categories.createCategory(clinicId, request.type, request.name)
            call.respond(HttpStatusCode.Created, category.toResponse())
        }
        put("/{name}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val type = call.categoryType()
            val oldName = call.categoryName()
            val request = call.receive<RenamePharmacyCategoryRequest>()
            val renamed = categories.renameCategory(clinicId, type, oldName, request.name)
            call.respond(renamed.toResponse())
        }
        delete("/{name}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val type = call.categoryType()
            val name = call.categoryName()
            categories.deleteCategory(clinicId, type, name)
            call.respond(HttpStatusCode.NoContent)
        }
    }

    route("/api/v1/clinics/{clinicId}/pharmacy-boxes") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(boxes.listBoxes(clinicId).map { it.toResponse() })
        }
        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<PharmacyBoxRequest>()
            val box = boxes.createBox(clinicId, request.name)
            call.respond(HttpStatusCode.Created, box.toResponse())
        }
        put("/{name}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val oldName = call.categoryName()
            val request = call.receive<RenamePharmacyBoxRequest>()
            val renamed = boxes.renameBox(clinicId, oldName, request.name)
            call.respond(renamed.toResponse())
        }
        delete("/{name}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PHARMACY)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val name = call.categoryName()
            boxes.deleteBox(clinicId, name)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

internal fun ClinicUser.toActor() = StockActor(userId = id, userName = username)

internal suspend fun ApplicationCall.findDrugInClinic(drugs: PharmacyDrugService, clinicId: String): PharmacyDrug {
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

private suspend fun ApplicationCall.findSupplierInClinic(suppliers: PharmacySupplierService, clinicId: String): PharmacySupplier {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing pharmacy supplier id")
    val supplier = suppliers.getSupplier(id)
    if (supplier.clinicId != clinicId) throw AppException.NotFound(code = "PHARMACY_SUPPLIER_NOT_FOUND", message = "Pharmacy supplier not found")
    return supplier
}

private fun ApplicationCall.categoryType(): String = request.queryParameters["type"]
    ?: throw AppException.Validation(code = "MISSING_TYPE", message = "Missing category type (form|drug)")

/** Shared by the categories and boxes routes — both key their `/{name}` path segment the same way. */
private fun ApplicationCall.categoryName(): String =
    parameters["name"] ?: throw AppException.Validation(code = "MISSING_NAME", message = "Missing name")

internal fun ApplicationCall.pharmacyClinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

/** Also used by [com.clinicsystem.api.routes.pharmacyDrugImageRoutes] — kept `internal` so both
 * route files agree on exactly one place that turns a stored [PharmacyDrug.imagePath] into the
 * URL clients fetch it from (same convention as `ClinicUserRoutes.toResponse`). */
internal fun PharmacyDrug.toResponse() = PharmacyDrugResponse(
    id = id, clinicId = clinicId, name = name, category = category, formCategory = formCategory,
    batchNumber = batchNumber, expirationDate = expirationDate, quantity = quantity,
    purchasePrice = purchasePrice, sellingPrice = sellingPrice, barcode = barcode, manufacturer = manufacturer,
    box = box, boxPosition = boxPosition, lowStockThreshold = lowStockThreshold,
    imagePath = if (imagePath != null) "/api/v1/clinics/$clinicId/pharmacy-drugs/$id/image" else null,
    supplierId = supplierId, code = code, strength = strength, usageAr = usageAr,
    genericName = genericName, unitsPerPack = unitsPerPack, unitName = unitName, unitPrice = unitPrice,
)

internal fun PharmacyTransaction.toResponse() = PharmacyTransactionResponse(
    id = id, clinicId = clinicId, type = type, items = Json.parseToJsonElement(itemsJson),
    totalAmount = totalAmount, date = date, customerName = customerName, handledBy = handledBy, createdAt = createdAt,
    discount = discount, costAmount = costAmount, paymentMethod = paymentMethod, patientId = patientId,
    prescriptionId = prescriptionId, referenceId = referenceId, supplierId = supplierId, invoiceNumber = invoiceNumber,
    customerId = customerId,
)

private fun PharmacySupplier.toResponse() = PharmacySupplierResponse(
    id = id, clinicId = clinicId, name = name, contactNumber = contactNumber, email = email, address = address, notes = notes,
)

private fun PharmacyCategory.toResponse() = PharmacyCategoryResponse(clinicId = clinicId, type = type, name = name)

private fun PharmacyBox.toResponse() = PharmacyBoxResponse(clinicId = clinicId, name = name)
