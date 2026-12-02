package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.greater
import org.jetbrains.exposed.v1.core.greaterEq
import org.jetbrains.exposed.v1.core.lessEq
import org.jetbrains.exposed.v1.core.notInList
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

/** One delivery of a drug: its own batch number, expiry date, remaining quantity (in units) and
 * purchase price (per pack). */
data class PharmacyBatch(
    val id: String,
    val clinicId: String,
    val drugId: String,
    val batchNumber: String?,
    val expiryDate: String?,
    val quantity: Int,
    val initialQuantity: Int,
    val purchasePrice: Double,
    val supplierId: String?,
    val invoiceNumber: String?,
    val receivedAt: String,
    val createdAt: String,
) {
    fun isExpired(today: LocalDate = LocalDate.now()): Boolean =
        expiryDate != null && expiryDate < today.toString()
}

/** One change to stock. [quantityDelta] is positive for stock coming in, negative for going out. */
data class PharmacyStockMovement(
    val id: String,
    val clinicId: String,
    val drugId: String,
    val batchId: String?,
    val type: String,
    val quantityDelta: Int,
    val unitCost: Double?,
    val unitPrice: Double?,
    val reason: String?,
    val referenceId: String?,
    val userId: String?,
    val userName: String?,
    val createdAt: String,
)

object StockMovementTypes {
    const val OPENING = "opening"
    const val RECEIVE = "receive"
    const val SALE = "sale"
    const val RETURN = "return"
    const val ADJUST = "adjust"
    const val DISPOSE = "dispose"
    /** An item sold that is not in the catalog: recorded so it can be returned, never touches stock. */
    const val ADHOC_SALE = "adhoc_sale"
    const val ADHOC_RETURN = "adhoc_return"
    /** A stock count's correction; its reference is the count's id. */
    const val COUNT = "count"
    /** Units sent back to the supplier. */
    const val SUPPLIER_RETURN = "supplier_return"

    val manual = setOf(ADJUST, DISPOSE)
    val adHoc = setOf(ADHOC_SALE, ADHOC_RETURN)
}

/** Sale lines for items not in the catalog carry a client-made id with this prefix instead of a drug id. */
const val AD_HOC_PREFIX = "adhoc-"

fun isAdHocItem(id: String): Boolean = id.startsWith(AD_HOC_PREFIX)

data class StockActor(val userId: String?, val userName: String?)

data class ReceiveLine(
    val drugId: String,
    val batchNumber: String?,
    val expiryDate: String?,
    /** In units (see [PharmacyDrug.unitsPerPack]). */
    val quantity: Int,
    /** Per pack. */
    val purchasePrice: Double,
    /** New per-pack selling price for the drug, if it changed with this delivery. */
    val sellingPrice: Double? = null,
    val unitPrice: Double? = null,
)

data class SaleLine(
    /** A drug id, or an [AD_HOC_PREFIX] id for an item not in the catalog. */
    val drugId: String,
    /** In units. */
    val quantity: Int,
    /** Price charged per unit; null uses the drug's own unit price. Required for an ad-hoc item. */
    val unitPrice: Double? = null,
    /** Ad-hoc item only: what the seller typed. */
    val name: String? = null,
    /** Ad-hoc item only: drug, supplies, cosmetics, baby, other. */
    val itemType: String? = null,
    /** Ad-hoc item only: cost per unit if the seller knows it, for profit reports. */
    val unitCost: Double? = null,
    /** Ad-hoc item only: a scanned barcode nothing in the catalog matched. */
    val barcode: String? = null,
)

data class SaleAllocation(
    val drugId: String,
    val drugName: String,
    val batchId: String?,
    val batchNumber: String?,
    val expiryDate: String?,
    val quantity: Int,
    val unitPrice: Double,
    val unitCost: Double,
)

data class StockOperationResult(
    val transaction: PharmacyTransaction,
    val allocations: List<SaleAllocation>,
    /** Units sold that no batch had stock for (only possible with allowShortfall, e.g. a sale
     * that was made offline and synced later). */
    val shortfalls: Map<String, Int>,
    val duplicate: Boolean = false,
)

data class ReturnLine(val drugId: String, val quantity: Int)

/** One counted item in a stock count: [counted] units actually on the shelf. */
data class CountLine(val drugId: String, val counted: Int)

data class CountResult(val drugId: String, val drugName: String, val before: Int, val after: Int) {
    val difference: Int get() = after - before
}

/** Units of one batch going back to the supplier. */
data class SupplierReturnLine(val batchId: String, val quantity: Int)

data class SalesSummary(
    val salesCount: Int,
    val salesTotal: Double,
    val discountTotal: Double,
    val costTotal: Double,
    val returnsCount: Int,
    val returnsTotal: Double,
    val purchasesTotal: Double,
    val disposedCost: Double,
) {
    val netSales: Double get() = salesTotal - returnsTotal
}

data class ExpiringBatch(val batch: PharmacyBatch, val drugName: String)

/**
 * Every stock change goes through here, inside one database transaction, so two devices selling
 * at the same time can never leave the counts out of step. Sales take stock from the batch that
 * expires first (FEFO) and never from an expired batch.
 */
class PharmacyStockService(private val database: Database, private val clock: () -> Instant = { Instant.now() }) {

    private suspend fun <T> tx(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun now() = clock().toString()
    private fun today(): LocalDate = LocalDate.ofInstant(clock(), java.time.ZoneId.systemDefault())

    // ---------------------------------------------------------------- reads

    suspend fun listBatches(clinicId: String, drugId: String? = null, includeEmpty: Boolean = false): List<PharmacyBatch> = tx {
        PharmacyBatchesTable.selectAll()
            .where {
                var cond = PharmacyBatchesTable.clinicId eq clinicId
                if (drugId != null) cond = cond and (PharmacyBatchesTable.drugId eq drugId)
                if (!includeEmpty) cond = cond and (PharmacyBatchesTable.quantity greater 0)
                cond
            }
            .map(::toBatch)
            .sortedWith(fefoOrder)
    }

    suspend fun getBatch(clinicId: String, batchId: String): PharmacyBatch = tx { batchInClinic(clinicId, batchId) }

    suspend fun listMovements(clinicId: String, drugId: String? = null, limit: Int = 200): List<PharmacyStockMovement> = tx {
        PharmacyStockMovementsTable.selectAll()
            .where {
                var cond = PharmacyStockMovementsTable.clinicId eq clinicId
                if (drugId != null) cond = cond and (PharmacyStockMovementsTable.drugId eq drugId)
                else cond = cond and (PharmacyStockMovementsTable.type notInList StockMovementTypes.adHoc.toList())
                cond
            }
            .orderBy(PharmacyStockMovementsTable.createdAt, SortOrder.DESC)
            .limit(limit.coerceIn(1, 2000))
            .map(::toMovement)
    }

    suspend fun expiringBatches(clinicId: String, withinDays: Int): List<ExpiringBatch> = tx {
        val limitDate = today().plusDays(withinDays.toLong()).toString()
        val names = drugNames(clinicId)
        PharmacyBatchesTable.selectAll()
            .where {
                (PharmacyBatchesTable.clinicId eq clinicId) and
                    (PharmacyBatchesTable.quantity greater 0) and
                    (PharmacyBatchesTable.expiryDate lessEq limitDate)
            }
            .map(::toBatch)
            .filter { it.expiryDate != null }
            .sortedWith(fefoOrder)
            .map { ExpiringBatch(it, names[it.drugId] ?: "") }
    }

    suspend fun findDrugByBarcode(clinicId: String, barcode: String): PharmacyDrug? = tx {
        val code = barcode.trim()
        val mapped = PharmacyDrugBarcodesTable.selectAll()
            .where { (PharmacyDrugBarcodesTable.clinicId eq clinicId) and (PharmacyDrugBarcodesTable.barcode eq code) }
            .singleOrNull()?.get(PharmacyDrugBarcodesTable.drugId)
        val drugRow = if (mapped != null) {
            PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.id eq mapped }.singleOrNull()
        } else {
            PharmacyDrugsTable.selectAll()
                .where { (PharmacyDrugsTable.clinicId eq clinicId) and (PharmacyDrugsTable.barcode eq code) }
                .firstOrNull()
                ?: PharmacyDrugsTable.selectAll()
                    .where { (PharmacyDrugsTable.clinicId eq clinicId) and (PharmacyDrugsTable.code eq code) }
                    .firstOrNull()
        }
        drugRow?.let { ExposedPharmacyDrugRepository.rowToDrug(it) }
    }

    suspend fun listBarcodes(clinicId: String, drugId: String): List<String> = tx {
        PharmacyDrugBarcodesTable.selectAll()
            .where { (PharmacyDrugBarcodesTable.clinicId eq clinicId) and (PharmacyDrugBarcodesTable.drugId eq drugId) }
            .map { it[PharmacyDrugBarcodesTable.barcode] }
    }

    suspend fun addBarcode(clinicId: String, drugId: String, barcode: String) = tx {
        drugInClinic(clinicId, drugId)
        linkBarcode(clinicId, drugId, barcode, failOnConflict = true)
    }

    suspend fun removeBarcode(clinicId: String, drugId: String, barcode: String) = tx {
        PharmacyDrugBarcodesTable.deleteWhere {
            (PharmacyDrugBarcodesTable.clinicId eq clinicId) and
                (PharmacyDrugBarcodesTable.drugId eq drugId) and
                (PharmacyDrugBarcodesTable.barcode eq barcode.trim())
        }
        Unit
    }

    suspend fun salesSummary(clinicId: String, from: String?, to: String?): SalesSummary = tx {
        val rows = PharmacyTransactionsTable.selectAll()
            .where {
                var cond = PharmacyTransactionsTable.clinicId eq clinicId
                if (from != null) cond = cond and (PharmacyTransactionsTable.date greaterEq from)
                if (to != null) cond = cond and (PharmacyTransactionsTable.date lessEq to)
                cond
            }.toList()
        val sales = rows.filter { it[PharmacyTransactionsTable.type] == "sale" }
        val returns = rows.filter { it[PharmacyTransactionsTable.type] == "return" }
        val purchases = rows.filter { it[PharmacyTransactionsTable.type] == "purchase" }
        val disposed = PharmacyStockMovementsTable.selectAll()
            .where {
                var cond = (PharmacyStockMovementsTable.clinicId eq clinicId) and (PharmacyStockMovementsTable.type eq StockMovementTypes.DISPOSE)
                if (from != null) cond = cond and (PharmacyStockMovementsTable.createdAt greaterEq from)
                if (to != null) cond = cond and (PharmacyStockMovementsTable.createdAt lessEq to)
                cond
            }
            .sumOf { -it[PharmacyStockMovementsTable.quantityDelta] * (it[PharmacyStockMovementsTable.unitCost] ?: 0.0) }
        SalesSummary(
            salesCount = sales.size,
            salesTotal = sales.sumOf { it[PharmacyTransactionsTable.totalAmount] },
            discountTotal = sales.sumOf { it[PharmacyTransactionsTable.discount] },
            costTotal = sales.sumOf { it[PharmacyTransactionsTable.costAmount] } - returns.sumOf { it[PharmacyTransactionsTable.costAmount] },
            returnsCount = returns.size,
            returnsTotal = returns.sumOf { it[PharmacyTransactionsTable.totalAmount] },
            purchasesTotal = purchases.sumOf { it[PharmacyTransactionsTable.totalAmount] },
            disposedCost = disposed,
        )
    }

    // ---------------------------------------------------------------- receiving

    suspend fun receive(
        clinicId: String,
        actor: StockActor,
        lines: List<ReceiveLine>,
        supplierId: String?,
        invoiceNumber: String?,
        date: String?,
        id: String? = null,
        /** "credit" adds the receipt to what the pharmacy owes [supplierId]; anything else is paid. */
        paymentMethod: String? = null,
    ): StockOperationResult = tx {
        if (lines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_RECEIPT", "A receipt needs at least one item")
        if (paymentMethod == CREDIT && supplierId == null) {
            throw AppException.Validation("PHARMACY_CREDIT_NEEDS_SUPPLIER", "A credit purchase needs a supplier")
        }
        existingTransaction(clinicId, id)?.let { return@tx StockOperationResult(it, emptyList(), emptyMap(), duplicate = true) }
        val txId = id ?: Ids.newId()
        val at = now()
        val items = mutableListOf<String>()
        var total = 0.0
        lines.forEach { line ->
            if (line.quantity <= 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity must be greater than zero")
            if (line.purchasePrice < 0) throw AppException.Validation("PHARMACY_PRICE_INVALID", "Price can't be negative")
            val drug = drugInClinic(clinicId, line.drugId)
            val expiry = normalizeDate(line.expiryDate)
            val batch = addToBatch(
                clinicId, drug, line.batchNumber?.trim()?.ifEmpty { null }, expiry, line.quantity, line.purchasePrice,
                supplierId, invoiceNumber, at,
            )
            insertMovement(clinicId, drug.id, batch.id, StockMovementTypes.RECEIVE, line.quantity, line.purchasePrice / drug.unitsPerPack, null, null, txId, actor, at)
            PharmacyDrugsTable.update({ PharmacyDrugsTable.id eq drug.id }) {
                it[purchasePrice] = line.purchasePrice
                if (line.sellingPrice != null) it[sellingPrice] = line.sellingPrice
                if (line.unitPrice != null) it[unitPrice] = line.unitPrice
                if (supplierId != null) it[PharmacyDrugsTable.supplierId] = supplierId
            }
            refreshSummary(drug.id)
            val lineTotal = line.purchasePrice * line.quantity / drug.unitsPerPack
            total += lineTotal
            items += jsonObject(
                "drugId" to drug.id, "drugName" to drug.name, "quantity" to line.quantity,
                "pricePerUnit" to line.purchasePrice / drug.unitsPerPack, "subtotal" to lineTotal,
                "batchId" to batch.id, "batchNumber" to batch.batchNumber, "expiryDate" to batch.expiryDate,
            )
        }
        val transaction = insertTransaction(
            id = txId, clinicId = clinicId, type = "purchase", items = items, total = total, cost = total,
            discount = 0.0, date = date ?: at, customerName = null, actor = actor, paymentMethod = paymentMethod,
            patientId = null, prescriptionId = null, referenceId = null, supplierId = supplierId, invoiceNumber = invoiceNumber, createdAt = at,
        )
        StockOperationResult(transaction, emptyList(), emptyMap())
    }

    // ---------------------------------------------------------------- selling

    suspend fun sell(
        clinicId: String,
        actor: StockActor,
        lines: List<SaleLine>,
        discount: Double = 0.0,
        paymentMethod: String? = null,
        customerName: String? = null,
        patientId: String? = null,
        prescriptionId: String? = null,
        date: String? = null,
        allowShortfall: Boolean = false,
        id: String? = null,
        customerId: String? = null,
        /** For a credit sale: the part the customer paid on the spot; the rest goes on their account. */
        paidNow: Double = 0.0,
        /** Loyalty points the customer spends on this sale (the app has taken their value off as [discount]). */
        redeemPoints: Int = 0,
    ): StockOperationResult = tx {
        if (lines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_SALE", "A sale needs at least one item")
        if (discount < 0) throw AppException.Validation("PHARMACY_DISCOUNT_INVALID", "Discount can't be negative")
        existingTransaction(clinicId, id)?.let { return@tx StockOperationResult(it, emptyList(), emptyMap(), duplicate = true) }
        val txId = id ?: Ids.newId()
        val at = now()
        val todayStr = today().toString()
        val allocations = mutableListOf<SaleAllocation>()
        val shortfalls = mutableMapOf<String, Int>()
        val items = mutableListOf<String>()
        var gross = 0.0
        var cost = 0.0
        lines.forEach { line ->
            if (line.quantity <= 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity must be greater than zero")
            if (isAdHocItem(line.drugId)) {
                val name = line.name?.trim().orEmpty()
                val price = line.unitPrice
                if (name.isEmpty()) throw AppException.Validation("PHARMACY_ADHOC_NAME_REQUIRED", "An item not in the catalog needs a name")
                if (price == null || price < 0) throw AppException.Validation("PHARMACY_ADHOC_PRICE_REQUIRED", "An item not in the catalog needs a price")
                val unitCost = line.unitCost?.takeIf { it >= 0 }
                insertMovement(clinicId, line.drugId, null, StockMovementTypes.ADHOC_SALE, -line.quantity, unitCost, price, name, txId, actor, at)
                val subtotal = price * line.quantity
                gross += subtotal
                cost += (unitCost ?: 0.0) * line.quantity
                items += jsonObject(
                    "drugId" to line.drugId, "drugName" to name, "quantity" to line.quantity,
                    "pricePerUnit" to price, "subtotal" to subtotal, "adHoc" to true,
                    "itemType" to (line.itemType ?: "other"), "unitCost" to unitCost, "barcode" to line.barcode?.trim()?.ifEmpty { null },
                )
                return@forEach
            }
            val drug = drugInClinic(clinicId, line.drugId)
            val price = line.unitPrice ?: drug.effectiveUnitPrice()
            val sellable = batchesOf(drug.id).filter { it.quantity > 0 && (it.expiryDate == null || it.expiryDate >= todayStr) }
            val available = sellable.sumOf { it.quantity }
            if (available < line.quantity && !allowShortfall) {
                throw AppException.Conflict(
                    "PHARMACY_INSUFFICIENT_STOCK",
                    "Not enough stock for ${drug.name}: ${line.quantity} requested, $available available",
                )
            }
            var remaining = line.quantity
            val lineAllocations = mutableListOf<SaleAllocation>()
            for (batch in sellable) {
                if (remaining == 0) break
                val take = minOf(remaining, batch.quantity)
                setBatchQuantity(batch.id, batch.quantity - take)
                val unitCost = batch.purchasePrice / drug.unitsPerPack
                insertMovement(clinicId, drug.id, batch.id, StockMovementTypes.SALE, -take, unitCost, price, null, txId, actor, at)
                lineAllocations += SaleAllocation(drug.id, drug.name, batch.id, batch.batchNumber, batch.expiryDate, take, price, unitCost)
                remaining -= take
            }
            if (remaining > 0) {
                val unitCost = drug.purchasePrice / drug.unitsPerPack
                insertMovement(clinicId, drug.id, null, StockMovementTypes.SALE, -remaining, unitCost, price, "Sold with no stock on record", txId, actor, at)
                lineAllocations += SaleAllocation(drug.id, drug.name, null, null, null, remaining, price, unitCost)
                shortfalls[drug.id] = (shortfalls[drug.id] ?: 0) + remaining
            }
            refreshSummary(drug.id)
            allocations += lineAllocations
            val subtotal = price * line.quantity
            gross += subtotal
            cost += lineAllocations.sumOf { it.quantity * it.unitCost }
            items += jsonObject(
                "drugId" to drug.id, "drugName" to drug.name, "quantity" to line.quantity,
                "pricePerUnit" to price, "subtotal" to subtotal,
                "batches" to RawJson(lineAllocations.joinToString(",", "[", "]") {
                    jsonObject("batchId" to it.batchId, "batchNumber" to it.batchNumber, "expiryDate" to it.expiryDate, "quantity" to it.quantity)
                }),
            )
        }
        if (discount > gross) throw AppException.Validation("PHARMACY_DISCOUNT_INVALID", "Discount can't be more than the sale total")
        // A sale made offline is already done: an unknown customer must not block it from syncing.
        val customer = customerId?.let { cid ->
            customerOrNull(clinicId, cid)
                ?: if (allowShortfall) null else throw AppException.NotFound("PHARMACY_CUSTOMER_NOT_FOUND", "Customer not found")
        }
        if (paymentMethod == CREDIT && customer == null && !allowShortfall) {
            throw AppException.Validation("PHARMACY_CREDIT_NEEDS_CUSTOMER", "A credit sale needs a customer account")
        }
        val total = gross - discount
        val transaction = insertTransaction(
            id = txId, clinicId = clinicId, type = "sale", items = items, total = total, cost = cost,
            discount = discount, date = date ?: at, customerName = customer?.name ?: customerName, actor = actor, paymentMethod = paymentMethod,
            patientId = patientId, prescriptionId = prescriptionId, referenceId = null, supplierId = null,
            invoiceNumber = nextCounter(clinicId, SALE_INVOICE_COUNTER).toString(), createdAt = at, customerId = customer?.id,
        )
        if (customer != null && paymentMethod == CREDIT && paidNow > 0) {
            insertPayment(clinicId, "$txId-paid", customer.id, minOf(paidNow, total), "دفعة عند البيع", txId, actor, at)
        }
        if (customer != null) {
            if (redeemPoints > 0) {
                val balance = loyaltyBalance(clinicId, customer.id)
                if (redeemPoints > balance && !allowShortfall) {
                    throw AppException.Validation("PHARMACY_POINTS_NOT_ENOUGH", "The customer has only $balance points")
                }
                val spend = minOf(redeemPoints, balance)
                if (spend > 0) insertLoyalty(clinicId, "$txId-redeem", customer.id, -spend, txId, "خصم بالنقاط", at)
            }
            val earned = loyaltyPointsFor(clinicId, total)
            if (earned > 0) insertLoyalty(clinicId, "$txId-earn", customer.id, earned, txId, null, at)
        }
        StockOperationResult(transaction, allocations, shortfalls)
    }

    /** Puts returned units back into the batches they were sold from. */
    suspend fun returnSale(
        clinicId: String,
        actor: StockActor,
        saleId: String,
        lines: List<ReturnLine>,
        reason: String?,
        id: String? = null,
    ): StockOperationResult = tx {
        if (lines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_RETURN", "A return needs at least one item")
        existingTransaction(clinicId, id)?.let { return@tx StockOperationResult(it, emptyList(), emptyMap(), duplicate = true) }
        val sale = existingTransaction(clinicId, saleId)
            ?: throw AppException.NotFound("PHARMACY_TRANSACTION_NOT_FOUND", "Sale not found")
        if (sale.type != "sale") throw AppException.Validation("PHARMACY_NOT_A_SALE", "Only a sale can be returned")
        val txId = id ?: Ids.newId()
        val at = now()
        val saleMovements = PharmacyStockMovementsTable.selectAll()
            .where { PharmacyStockMovementsTable.referenceId eq saleId }
            .map(::toMovement)
        val items = mutableListOf<String>()
        val allocations = mutableListOf<SaleAllocation>()
        var refund = 0.0
        var cost = 0.0
        lines.forEach { line ->
            if (line.quantity <= 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity must be greater than zero")
            if (isAdHocItem(line.drugId)) {
                val mine = saleMovements.filter { it.drugId == line.drugId }
                val sold = mine.filter { it.type == StockMovementTypes.ADHOC_SALE }
                if (sold.isEmpty()) throw AppException.NotFound("PHARMACY_ADHOC_NOT_IN_SALE", "This item is not in the sale")
                val returnable = -sold.sumOf { it.quantityDelta } - mine.filter { it.type == StockMovementTypes.ADHOC_RETURN }.sumOf { it.quantityDelta }
                val name = sold.first().reason ?: ""
                if (line.quantity > returnable) {
                    throw AppException.Validation("PHARMACY_RETURN_TOO_MANY", "Only $returnable of $name can still be returned from this sale")
                }
                val price = sold.first().unitPrice ?: 0.0
                val unitCost = sold.first().unitCost
                insertMovement(clinicId, line.drugId, null, StockMovementTypes.ADHOC_RETURN, line.quantity, unitCost, price, name, saleId, actor, at)
                refund += line.quantity * price
                cost += line.quantity * (unitCost ?: 0.0)
                items += jsonObject("drugId" to line.drugId, "drugName" to name, "quantity" to line.quantity, "adHoc" to true)
                return@forEach
            }
            val drug = drugInClinic(clinicId, line.drugId)
            val drugMovements = saleMovements.filter { it.drugId == drug.id }
            // Units still returnable from each batch slot (null = sold with no batch).
            val slots = drugMovements.filter { it.type == StockMovementTypes.SALE }
                .groupBy { it.batchId }
                .mapValues { (batchId, sold) ->
                    val returned = drugMovements.filter { it.type == StockMovementTypes.RETURN && it.batchId == batchId }.sumOf { it.quantityDelta }
                    Triple(-sold.sumOf { it.quantityDelta } - returned, sold.first().unitPrice ?: 0.0, sold.first().unitCost ?: 0.0)
                }
            val returnable = slots.values.sumOf { it.first }
            if (line.quantity > returnable) {
                throw AppException.Validation("PHARMACY_RETURN_TOO_MANY", "Only $returnable of ${drug.name} can still be returned from this sale")
            }
            var remaining = line.quantity
            // Latest-expiring batch first, so the stock that goes back is the freshest.
            val ordered = slots.entries.sortedByDescending { e -> e.key?.let { batchOrNull(it)?.expiryDate } ?: "" }
            for ((batchId, slot) in ordered) {
                if (remaining == 0) break
                val take = minOf(remaining, slot.first)
                if (take <= 0) continue
                val target = batchId?.let { batchOrNull(it) }
                    ?: addToBatch(clinicId, drug, null, null, 0, drug.purchasePrice, null, null, at)
                setBatchQuantity(target.id, target.quantity + take)
                insertMovement(clinicId, drug.id, batchId ?: target.id, StockMovementTypes.RETURN, take, slot.third, slot.second, reason, saleId, actor, at)
                allocations += SaleAllocation(drug.id, drug.name, target.id, target.batchNumber, target.expiryDate, take, slot.second, slot.third)
                refund += take * slot.second
                cost += take * slot.third
                remaining -= take
            }
            refreshSummary(drug.id)
            items += jsonObject("drugId" to drug.id, "drugName" to drug.name, "quantity" to line.quantity)
        }
        // A discounted sale refunds proportionally.
        val saleGross = sale.totalAmount + sale.discount
        if (saleGross > 0 && sale.discount > 0) refund *= sale.totalAmount / saleGross
        val transaction = insertTransaction(
            id = txId, clinicId = clinicId, type = "return", items = items, total = refund, cost = cost,
            discount = 0.0, date = at, customerName = sale.customerName, actor = actor, paymentMethod = sale.paymentMethod,
            patientId = sale.patientId, prescriptionId = sale.prescriptionId, referenceId = saleId, supplierId = null,
            invoiceNumber = sale.invoiceNumber, createdAt = at, customerId = sale.customerId,
        )
        // Points earned on what was returned come off again, never below zero.
        sale.customerId?.let { cid ->
            val back = minOf(loyaltyPointsFor(clinicId, refund), loyaltyBalance(clinicId, cid))
            if (back > 0) insertLoyalty(clinicId, "$txId-earn", cid, -back, txId, "مرتجع", at)
        }
        StockOperationResult(transaction, allocations, emptyMap())
    }

    // ---------------------------------------------------------------- stock count

    /**
     * Sets each counted item's stock to what was counted on the shelf. Shortages come off the
     * earliest-expiring batches first; extra units go to the latest one. Sending the same count
     * [id] again changes nothing.
     */
    suspend fun countStock(clinicId: String, actor: StockActor, id: String, lines: List<CountLine>, note: String?): List<CountResult> = tx {
        if (lines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_COUNT", "A count needs at least one item")
        val already = PharmacyStockMovementsTable.selectAll()
            .where { (PharmacyStockMovementsTable.referenceId eq id) and (PharmacyStockMovementsTable.type eq StockMovementTypes.COUNT) }
            .toList()
        if (already.isNotEmpty() && already.any { it[PharmacyStockMovementsTable.clinicId] != clinicId }) {
            throw AppException.Conflict("PHARMACY_COUNT_ID_TAKEN", "A count with this id already exists")
        }
        val done = already.isNotEmpty() || PharmacyCountersTable.selectAll()
            .where { (PharmacyCountersTable.clinicId eq clinicId) and (PharmacyCountersTable.name eq "count:$id") }.any()
        val at = now()
        val reason = listOfNotNull("جرد", note?.trim()?.ifEmpty { null }).joinToString(": ")
        val results = lines.groupBy { it.drugId }.map { (drugId, same) ->
            val counted = same.last().counted
            if (counted < 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity can't be negative")
            val drug = drugInClinic(clinicId, drugId)
            val batches = batchesOf(drug.id)
            val before = batches.sumOf { it.quantity }
            if (done) return@map CountResult(drug.id, drug.name, before, before)
            var delta = counted - before
            if (delta < 0) {
                for (b in batches.filter { it.quantity > 0 }) {
                    if (delta == 0) break
                    val take = minOf(-delta, b.quantity)
                    setBatchQuantity(b.id, b.quantity - take)
                    insertMovement(clinicId, drug.id, b.id, StockMovementTypes.COUNT, -take, b.purchasePrice / drug.unitsPerPack, null, reason, id, actor, at)
                    delta += take
                }
            } else if (delta > 0) {
                val target = batches.lastOrNull { it.quantity > 0 } ?: batches.lastOrNull()
                    ?: addToBatch(clinicId, drug, null, null, 0, drug.purchasePrice, null, null, at)
                setBatchQuantity(target.id, target.quantity + delta)
                insertMovement(clinicId, drug.id, target.id, StockMovementTypes.COUNT, delta, target.purchasePrice / drug.unitsPerPack, null, reason, id, actor, at)
            }
            refreshSummary(drug.id)
            CountResult(drug.id, drug.name, before, counted)
        }
        // Remembers the count even when nothing differed, so a resend stays a no-op.
        if (!done) nextCounter(clinicId, "count:$id")
        results
    }

    // ---------------------------------------------------------------- return to supplier

    /**
     * Sends units of given batches back to [supplierId] (near expiry, damaged…). Their cost comes
     * off what the pharmacy owes that supplier.
     */
    suspend fun returnToSupplier(
        clinicId: String,
        actor: StockActor,
        supplierId: String,
        lines: List<SupplierReturnLine>,
        reason: String?,
        id: String? = null,
    ): StockOperationResult = tx {
        if (lines.isEmpty()) throw AppException.Validation("PHARMACY_EMPTY_RETURN", "A return needs at least one item")
        existingTransaction(clinicId, id)?.let { return@tx StockOperationResult(it, emptyList(), emptyMap(), duplicate = true) }
        val supplier = PharmacySuppliersTable.selectAll().where { PharmacySuppliersTable.id eq supplierId }.singleOrNull()
        if (supplier == null || supplier[PharmacySuppliersTable.clinicId] != clinicId) {
            throw AppException.NotFound("PHARMACY_SUPPLIER_NOT_FOUND", "Supplier not found")
        }
        val txId = id ?: Ids.newId()
        val at = now()
        val items = mutableListOf<String>()
        var total = 0.0
        lines.forEach { line ->
            if (line.quantity <= 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity must be greater than zero")
            val batch = batchInClinic(clinicId, line.batchId)
            if (line.quantity > batch.quantity) {
                throw AppException.Validation("PHARMACY_RETURN_TOO_MANY", "Only ${batch.quantity} left in this batch")
            }
            val drug = drugInClinic(clinicId, batch.drugId)
            val unitCost = batch.purchasePrice / drug.unitsPerPack
            setBatchQuantity(batch.id, batch.quantity - line.quantity)
            insertMovement(clinicId, drug.id, batch.id, StockMovementTypes.SUPPLIER_RETURN, -line.quantity, unitCost, null, reason, txId, actor, at)
            refreshSummary(drug.id)
            val subtotal = unitCost * line.quantity
            total += subtotal
            items += jsonObject(
                "drugId" to drug.id, "drugName" to drug.name, "quantity" to line.quantity, "pricePerUnit" to unitCost,
                "subtotal" to subtotal, "batchId" to batch.id, "batchNumber" to batch.batchNumber, "expiryDate" to batch.expiryDate,
            )
        }
        val transaction = insertTransaction(
            id = txId, clinicId = clinicId, type = "supplier_return", items = items, total = total, cost = total,
            discount = 0.0, date = at, customerName = reason?.trim()?.ifEmpty { null }, actor = actor, paymentMethod = CREDIT,
            patientId = null, prescriptionId = null, referenceId = null, supplierId = supplierId, invoiceNumber = null, createdAt = at,
        )
        StockOperationResult(transaction, emptyList(), emptyMap())
    }

    // ---------------------------------------------------------------- prices

    /**
     * Changes the selling price (per pack, and per unit when set) of [drugIds] by [percent]
     * (10 = 10% up, -5 = 5% down), rounded up to a multiple of [roundTo] (0 = no rounding).
     */
    suspend fun reprice(clinicId: String, drugIds: List<String>, percent: Double, roundTo: Int): List<PharmacyDrug> = tx {
        if (percent <= -100) throw AppException.Validation("PHARMACY_PERCENT_INVALID", "Prices can't go down by 100% or more")
        fun round(v: Double): Double {
            val r = v * (1 + percent / 100.0)
            return if (roundTo > 0) Math.ceil(r / roundTo) * roundTo else round2(r)
        }
        drugIds.distinct().map { drugId ->
            val drug = drugInClinic(clinicId, drugId)
            PharmacyDrugsTable.update({ PharmacyDrugsTable.id eq drug.id }) {
                it[sellingPrice] = round(drug.sellingPrice)
                if (drug.unitPrice != null) it[unitPrice] = round(drug.unitPrice)
            }
            drugInClinic(clinicId, drug.id)
        }
    }

    // ---------------------------------------------------------------- manual changes

    /** Stock count correction or disposal of a batch. Always needs a reason. */
    suspend fun adjustBatch(
        clinicId: String,
        actor: StockActor,
        batchId: String,
        type: String,
        newQuantity: Int,
        reason: String,
    ): PharmacyBatch = tx {
        if (type !in StockMovementTypes.manual) throw AppException.Validation("PHARMACY_ADJUST_TYPE_INVALID", "type must be adjust or dispose")
        if (reason.isBlank()) throw AppException.Validation("PHARMACY_REASON_REQUIRED", "A reason is required")
        if (newQuantity < 0) throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Quantity can't be negative")
        val batch = batchInClinic(clinicId, batchId)
        if (type == StockMovementTypes.DISPOSE && newQuantity > batch.quantity) {
            throw AppException.Validation("PHARMACY_QUANTITY_INVALID", "Disposing can only lower the quantity")
        }
        val delta = newQuantity - batch.quantity
        if (delta != 0) {
            val drug = drugInClinic(clinicId, batch.drugId)
            setBatchQuantity(batch.id, newQuantity)
            insertMovement(clinicId, batch.drugId, batch.id, type, delta, batch.purchasePrice / drug.unitsPerPack, null, reason, null, actor, now())
            refreshSummary(batch.drugId)
        }
        batchInClinic(clinicId, batchId)
    }

    suspend fun updateBatchDetails(
        clinicId: String,
        batchId: String,
        batchNumber: String?,
        expiryDate: String?,
        purchasePrice: Double?,
    ): PharmacyBatch = tx {
        val batch = batchInClinic(clinicId, batchId)
        PharmacyBatchesTable.update({ PharmacyBatchesTable.id eq batch.id }) {
            it[PharmacyBatchesTable.batchNumber] = batchNumber?.trim()?.ifEmpty { null }
            it[PharmacyBatchesTable.expiryDate] = normalizeDate(expiryDate)
            if (purchasePrice != null) it[PharmacyBatchesTable.purchasePrice] = purchasePrice
        }
        refreshSummary(batch.drugId)
        batchInClinic(clinicId, batchId)
    }

    // ---------------------------------------------------------------- drug create/edit hooks

    /** Called after a drug is created through the plain drug endpoint: its starting quantity
     * becomes an opening batch, and its barcode is registered for scanning. */
    suspend fun onDrugCreated(drug: PharmacyDrug, actor: StockActor) = tx {
        drug.barcode?.let { linkBarcode(drug.clinicId, drug.id, it, failOnConflict = false) }
        if (drug.quantity > 0) {
            val at = now()
            val batch = addToBatch(
                drug.clinicId, drug, drug.batchNumber, normalizeDate(drug.expirationDate), drug.quantity,
                drug.purchasePrice, drug.supplierId, null, at,
            )
            insertMovement(drug.clinicId, drug.id, batch.id, StockMovementTypes.OPENING, drug.quantity, drug.purchasePrice / drug.unitsPerPack, null, "Opening balance", null, actor, at)
        }
        refreshSummary(drug.id)
    }

    /**
     * Called after a plain drug edit. Older app versions change stock by editing the drug's
     * quantity, batch number and expiry directly; this turns those edits into batch changes
     * with a movement on record, so both kinds of client stay correct.
     */
    suspend fun onDrugEdited(before: PharmacyDrug, after: PharmacyDrug, actor: StockActor) = tx {
        val at = now()
        if (after.barcode != null && after.barcode != before.barcode) {
            linkBarcode(after.clinicId, after.id, after.barcode, failOnConflict = false)
        }
        val batches = batchesOf(after.id)
        if (before.unitsPerPack != after.unitsPerPack) {
            // Pack size changed: rescale stock held in units so the number of packs stays the same.
            batches.forEach { b ->
                val scaled = b.quantity * after.unitsPerPack / before.unitsPerPack
                if (scaled != b.quantity) {
                    setBatchQuantity(b.id, scaled)
                    insertMovement(after.clinicId, after.id, b.id, StockMovementTypes.ADJUST, scaled - b.quantity, null, null, "Pack size changed", null, actor, at)
                }
            }
            refreshSummary(after.id)
            return@tx
        }
        val nonEmpty = batches.filter { it.quantity > 0 }
        if (nonEmpty.size == 1 && (after.batchNumber != before.batchNumber || after.expirationDate != before.expirationDate)) {
            PharmacyBatchesTable.update({ PharmacyBatchesTable.id eq nonEmpty[0].id }) {
                it[batchNumber] = after.batchNumber
                it[expiryDate] = normalizeDate(after.expirationDate)
            }
        }
        val currentTotal = batches.sumOf { it.quantity }
        val delta = after.quantity - currentTotal
        if (after.quantity != before.quantity && delta != 0) {
            if (delta > 0) {
                val batch = addToBatch(
                    after.clinicId, after, after.batchNumber, normalizeDate(after.expirationDate), delta,
                    after.purchasePrice, after.supplierId, null, at,
                )
                insertMovement(after.clinicId, after.id, batch.id, StockMovementTypes.ADJUST, delta, after.purchasePrice / after.unitsPerPack, null, "Quantity edited", null, actor, at)
            } else {
                var remaining = -delta
                for (b in batchesOf(after.id).filter { it.quantity > 0 }) {
                    if (remaining == 0) break
                    val take = minOf(remaining, b.quantity)
                    setBatchQuantity(b.id, b.quantity - take)
                    insertMovement(after.clinicId, after.id, b.id, StockMovementTypes.ADJUST, -take, b.purchasePrice / after.unitsPerPack, null, "Quantity edited", null, actor, at)
                    remaining -= take
                }
            }
        }
        refreshSummary(after.id)
    }

    suspend fun onDrugDeleted(clinicId: String, drugId: String) = tx {
        PharmacyBatchesTable.deleteWhere { PharmacyBatchesTable.drugId eq drugId }
        PharmacyDrugBarcodesTable.deleteWhere { (PharmacyDrugBarcodesTable.clinicId eq clinicId) and (PharmacyDrugBarcodesTable.drugId eq drugId) }
        Unit
    }

    // ---------------------------------------------------------------- helpers (inside a transaction)

    private fun drugInClinic(clinicId: String, drugId: String): PharmacyDrug {
        val row = PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.id eq drugId }.singleOrNull()
        val drug = row?.let { ExposedPharmacyDrugRepository.rowToDrug(it) }
        if (drug == null || drug.clinicId != clinicId) {
            throw AppException.NotFound("PHARMACY_DRUG_NOT_FOUND", "Pharmacy drug not found")
        }
        return drug
    }

    private fun drugNames(clinicId: String): Map<String, String> =
        PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.clinicId eq clinicId }
            .associate { it[PharmacyDrugsTable.id] to it[PharmacyDrugsTable.name] }

    private fun batchOrNull(batchId: String): PharmacyBatch? =
        PharmacyBatchesTable.selectAll().where { PharmacyBatchesTable.id eq batchId }.singleOrNull()?.let(::toBatch)

    private fun batchInClinic(clinicId: String, batchId: String): PharmacyBatch {
        val batch = batchOrNull(batchId)
        if (batch == null || batch.clinicId != clinicId) throw AppException.NotFound("PHARMACY_BATCH_NOT_FOUND", "Batch not found")
        return batch
    }

    private fun batchesOf(drugId: String): List<PharmacyBatch> =
        PharmacyBatchesTable.selectAll().where { PharmacyBatchesTable.drugId eq drugId }.map(::toBatch).sortedWith(fefoOrder)

    private fun setBatchQuantity(batchId: String, quantity: Int) {
        PharmacyBatchesTable.update({ PharmacyBatchesTable.id eq batchId }) { it[PharmacyBatchesTable.quantity] = quantity }
    }

    /** Adds to the batch with the same number and expiry if there is one, otherwise opens a new batch. */
    private fun addToBatch(
        clinicId: String,
        drug: PharmacyDrug,
        batchNumber: String?,
        expiry: String?,
        quantity: Int,
        purchasePrice: Double,
        supplierId: String?,
        invoiceNumber: String?,
        at: String,
    ): PharmacyBatch {
        val match = batchesOf(drug.id).firstOrNull { it.batchNumber == batchNumber && it.expiryDate == expiry && it.purchasePrice == purchasePrice }
        if (match != null) {
            PharmacyBatchesTable.update({ PharmacyBatchesTable.id eq match.id }) {
                it[PharmacyBatchesTable.quantity] = match.quantity + quantity
                it[initialQuantity] = match.initialQuantity + quantity
            }
            return batchOrNull(match.id)!!
        }
        val id = Ids.newId()
        PharmacyBatchesTable.insert {
            it[PharmacyBatchesTable.id] = id
            it[PharmacyBatchesTable.clinicId] = clinicId
            it[drugId] = drug.id
            it[PharmacyBatchesTable.batchNumber] = batchNumber
            it[expiryDate] = expiry
            it[PharmacyBatchesTable.quantity] = quantity
            it[initialQuantity] = quantity
            it[PharmacyBatchesTable.purchasePrice] = purchasePrice
            it[PharmacyBatchesTable.supplierId] = supplierId
            it[PharmacyBatchesTable.invoiceNumber] = invoiceNumber
            it[receivedAt] = at
            it[createdAt] = at
        }
        return batchOrNull(id)!!
    }

    /** Keeps pharmacy_drugs' quantity / batch number / expiry as a summary of its batches. */
    private fun refreshSummary(drugId: String) {
        val batches = batchesOf(drugId).filter { it.quantity > 0 }
        val nearest = batches.firstOrNull()
        PharmacyDrugsTable.update({ PharmacyDrugsTable.id eq drugId }) {
            it[quantity] = batches.sumOf { b -> b.quantity }
            if (nearest != null) {
                it[batchNumber] = nearest.batchNumber
                it[expirationDate] = nearest.expiryDate
            }
        }
    }

    private fun linkBarcode(clinicId: String, drugId: String, barcode: String, failOnConflict: Boolean) {
        val code = barcode.trim()
        if (code.isEmpty()) return
        val existing = PharmacyDrugBarcodesTable.selectAll()
            .where { (PharmacyDrugBarcodesTable.clinicId eq clinicId) and (PharmacyDrugBarcodesTable.barcode eq code) }
            .singleOrNull()?.get(PharmacyDrugBarcodesTable.drugId)
        if (existing == drugId) return
        if (existing != null) {
            if (failOnConflict) throw AppException.Conflict("PHARMACY_BARCODE_TAKEN", "This barcode already belongs to another drug")
            return
        }
        PharmacyDrugBarcodesTable.insert {
            it[PharmacyDrugBarcodesTable.clinicId] = clinicId
            it[PharmacyDrugBarcodesTable.barcode] = code
            it[PharmacyDrugBarcodesTable.drugId] = drugId
        }
    }

    private fun insertMovement(
        clinicId: String, drugId: String, batchId: String?, type: String, delta: Int,
        unitCost: Double?, unitPrice: Double?, reason: String?, referenceId: String?, actor: StockActor, at: String,
    ) {
        PharmacyStockMovementsTable.insert {
            it[id] = Ids.newId()
            it[PharmacyStockMovementsTable.clinicId] = clinicId
            it[PharmacyStockMovementsTable.drugId] = drugId
            it[PharmacyStockMovementsTable.batchId] = batchId
            it[PharmacyStockMovementsTable.type] = type
            it[quantityDelta] = delta
            it[PharmacyStockMovementsTable.unitCost] = unitCost
            it[PharmacyStockMovementsTable.unitPrice] = unitPrice
            it[PharmacyStockMovementsTable.reason] = reason
            it[PharmacyStockMovementsTable.referenceId] = referenceId
            it[userId] = actor.userId
            it[userName] = actor.userName
            it[createdAt] = at
        }
    }

    private fun existingTransaction(clinicId: String, id: String?): PharmacyTransaction? {
        if (id == null) return null
        val row = PharmacyTransactionsTable.selectAll().where { PharmacyTransactionsTable.id eq id }.singleOrNull() ?: return null
        val transaction = ExposedPharmacyTransactionRepository.rowToTransaction(row)
        if (transaction.clinicId != clinicId) throw AppException.Conflict("PHARMACY_TRANSACTION_ID_TAKEN", "A pharmacy transaction with this id already exists")
        return transaction
    }

    private fun insertTransaction(
        id: String, clinicId: String, type: String, items: List<String>, total: Double, cost: Double, discount: Double,
        date: String, customerName: String?, actor: StockActor, paymentMethod: String?, patientId: String?,
        prescriptionId: String?, referenceId: String?, supplierId: String?, invoiceNumber: String?, createdAt: String,
        customerId: String? = null,
    ): PharmacyTransaction {
        val transaction = PharmacyTransaction(
            id = id, clinicId = clinicId, type = type, itemsJson = items.joinToString(",", "[", "]"),
            totalAmount = round2(total), date = date, customerName = customerName, handledBy = actor.userName,
            createdAt = createdAt, discount = round2(discount), costAmount = round2(cost), paymentMethod = paymentMethod,
            patientId = patientId, prescriptionId = prescriptionId, referenceId = referenceId,
            supplierId = supplierId, invoiceNumber = invoiceNumber, customerId = customerId,
        )
        ExposedPharmacyTransactionRepository.insertRow(transaction)
        return transaction
    }

    private fun toBatch(row: ResultRow) = PharmacyBatch(
        id = row[PharmacyBatchesTable.id],
        clinicId = row[PharmacyBatchesTable.clinicId],
        drugId = row[PharmacyBatchesTable.drugId],
        batchNumber = row[PharmacyBatchesTable.batchNumber],
        expiryDate = row[PharmacyBatchesTable.expiryDate],
        quantity = row[PharmacyBatchesTable.quantity],
        initialQuantity = row[PharmacyBatchesTable.initialQuantity],
        purchasePrice = row[PharmacyBatchesTable.purchasePrice],
        supplierId = row[PharmacyBatchesTable.supplierId],
        invoiceNumber = row[PharmacyBatchesTable.invoiceNumber],
        receivedAt = row[PharmacyBatchesTable.receivedAt],
        createdAt = row[PharmacyBatchesTable.createdAt],
    )

    private fun toMovement(row: ResultRow) = PharmacyStockMovement(
        id = row[PharmacyStockMovementsTable.id],
        clinicId = row[PharmacyStockMovementsTable.clinicId],
        drugId = row[PharmacyStockMovementsTable.drugId],
        batchId = row[PharmacyStockMovementsTable.batchId],
        type = row[PharmacyStockMovementsTable.type],
        quantityDelta = row[PharmacyStockMovementsTable.quantityDelta],
        unitCost = row[PharmacyStockMovementsTable.unitCost],
        unitPrice = row[PharmacyStockMovementsTable.unitPrice],
        reason = row[PharmacyStockMovementsTable.reason],
        referenceId = row[PharmacyStockMovementsTable.referenceId],
        userId = row[PharmacyStockMovementsTable.userId],
        userName = row[PharmacyStockMovementsTable.userName],
        createdAt = row[PharmacyStockMovementsTable.createdAt],
    )

    private fun customerOrNull(clinicId: String, customerId: String): PharmacyCustomer? =
        PharmacyCustomersTable.selectAll()
            .where { (PharmacyCustomersTable.id eq customerId) and (PharmacyCustomersTable.clinicId eq clinicId) }
            .singleOrNull()?.let(PharmacyCustomerService::toCustomer)

    companion object {
        const val CREDIT = "credit"
        const val SALE_INVOICE_COUNTER = "sale_invoice"

        /** Expiring first; batches without an expiry date last; then oldest delivery first. */
        val fefoOrder: Comparator<PharmacyBatch> = compareBy<PharmacyBatch>({ it.expiryDate == null }, { it.expiryDate }, { it.receivedAt })

        /** Accepts "2027-05-01", "2027-05-01T00:00:00.000" or "2027-05" (end of that month). */
        fun normalizeDate(value: String?): String? {
            val v = value?.trim()?.ifEmpty { null } ?: return null
            Regex("""^(\d{4})-(\d{2})-(\d{2})""").find(v)?.let { m ->
                return runCatching { LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt()).toString() }
                    .getOrElse { throw AppException.Validation("PHARMACY_DATE_INVALID", "Invalid date: $v") }
            }
            Regex("""^(\d{4})-(\d{2})$""").find(v)?.let { m ->
                return runCatching { java.time.YearMonth.of(m.groupValues[1].toInt(), m.groupValues[2].toInt()).atEndOfMonth().toString() }
                    .getOrElse { throw AppException.Validation("PHARMACY_DATE_INVALID", "Invalid date: $v") }
            }
            throw AppException.Validation("PHARMACY_DATE_INVALID", "Invalid date: $v")
        }

        private fun round2(v: Double) = Math.round(v * 100.0) / 100.0
    }
}

fun PharmacyDrug.effectiveUnitPrice(): Double = unitPrice ?: (sellingPrice / unitsPerPack)

// ---------------------------------------------------------------- tiny JSON writer

/** Already-encoded JSON, written as-is by [jsonObject]. */
internal class RawJson(val json: String)

internal fun jsonObject(vararg pairs: Pair<String, Any?>): String = pairs.joinToString(",", "{", "}") { (k, v) ->
    "${jsonString(k)}:${jsonValue(v)}"
}

private fun jsonValue(v: Any?): String = when (v) {
    null -> "null"
    is RawJson -> v.json
    is Number, is Boolean -> v.toString()
    else -> jsonString(v.toString())
}

private fun jsonString(s: String): String = buildString {
    append('"')
    s.forEach { c ->
        when (c) {
            '"' -> append("\\\"")
            '\\' -> append("\\\\")
            '\n' -> append("\\n")
            '\r' -> append("\\r")
            '\t' -> append("\\t")
            else -> if (c < ' ') append("\\u%04x".format(c.code)) else append(c)
        }
    }
    append('"')
}

// ---------------------------------------------------------------- shared helpers (inside a transaction)

/** Next value of a per-clinic counter, e.g. sale invoice numbers. Starts at 1. */
internal fun nextCounter(clinicId: String, name: String): Int {
    val current = PharmacyCountersTable.selectAll()
        .where { (PharmacyCountersTable.clinicId eq clinicId) and (PharmacyCountersTable.name eq name) }
        .singleOrNull()?.get(PharmacyCountersTable.value)
    return if (current == null) {
        PharmacyCountersTable.insert {
            it[PharmacyCountersTable.clinicId] = clinicId
            it[PharmacyCountersTable.name] = name
            it[value] = 1
        }
        1
    } else {
        PharmacyCountersTable.update({ (PharmacyCountersTable.clinicId eq clinicId) and (PharmacyCountersTable.name eq name) }) {
            it[value] = current + 1
        }
        current + 1
    }
}

internal fun insertPayment(
    clinicId: String, id: String, customerId: String, amount: Double, note: String?, referenceId: String?, actor: StockActor, at: String,
) {
    PharmacyCustomerPaymentsTable.insert {
        it[PharmacyCustomerPaymentsTable.id] = id
        it[PharmacyCustomerPaymentsTable.clinicId] = clinicId
        it[PharmacyCustomerPaymentsTable.customerId] = customerId
        it[PharmacyCustomerPaymentsTable.amount] = Math.round(amount * 100.0) / 100.0
        it[PharmacyCustomerPaymentsTable.note] = note
        it[PharmacyCustomerPaymentsTable.referenceId] = referenceId
        it[userName] = actor.userName
        it[createdAt] = at
    }
}
