package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.greaterEq
import org.jetbrains.exposed.v1.core.inList
import org.jetbrains.exposed.v1.core.isNotNull
import org.jetbrains.exposed.v1.core.isNull
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

// ================================================================ supplier accounts

data class SupplierBalance(
    val supplierId: String,
    val name: String,
    val phone: String?,
    /** What the pharmacy still owes this supplier. */
    val balance: Double,
    val creditPurchases: Double,
    val paid: Double,
    val lastActivity: String?,
)

data class PharmacySupplierPayment(
    val id: String,
    val supplierId: String,
    val amount: Double,
    val method: String,
    val note: String?,
    val userName: String?,
    val createdAt: String,
)

/** One line of a supplier's account. [amount] is positive when it adds to what the pharmacy owes. */
data class SupplierStatementEntry(
    val type: String,
    val id: String,
    val date: String,
    val amount: Double,
    val invoiceNumber: String?,
    val note: String?,
)

data class SupplierStatement(val supplier: SupplierBalance, val entries: List<SupplierStatementEntry>)

/**
 * What the pharmacy owes each supplier: deliveries received on credit ("آجل") less the payments
 * made to them. Deliveries paid on receipt (cash, or no method: every receipt before this existed)
 * appear in the statement for reference but don't change the balance.
 */
class PharmacySupplierAccountService(private val database: Database, private val clock: () -> Instant = { Instant.now() }) {

    private suspend fun <T> tx(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    suspend fun list(clinicId: String): List<SupplierBalance> = tx {
        val suppliers = PharmacySuppliersTable.selectAll().where { PharmacySuppliersTable.clinicId eq clinicId }.toList()
        val entries = entriesFor(clinicId, null).groupBy { it.first }
        suppliers.map { row -> balanceOf(row, entries[row[PharmacySuppliersTable.id]].orEmpty().map { it.second }) }
            .sortedWith(compareByDescending<SupplierBalance> { it.balance }.thenBy { it.name })
    }

    suspend fun statement(clinicId: String, supplierId: String): SupplierStatement = tx {
        val row = supplierRow(clinicId, supplierId)
        val entries = entriesFor(clinicId, supplierId).map { it.second }.sortedBy { it.date }
        SupplierStatement(balanceOf(row, entries), entries)
    }

    suspend fun addPayment(
        clinicId: String, actor: StockActor, supplierId: String, amount: Double, method: String?, note: String?, id: String? = null,
    ): PharmacySupplierPayment = tx {
        supplierRow(clinicId, supplierId)
        if (amount <= 0) throw AppException.Validation("PHARMACY_PAYMENT_INVALID", "Payment must be greater than zero")
        if (id != null) {
            PharmacySupplierPaymentsTable.selectAll().where { PharmacySupplierPaymentsTable.id eq id }.singleOrNull()?.let { row ->
                if (row[PharmacySupplierPaymentsTable.clinicId] != clinicId) throw AppException.Conflict("PHARMACY_PAYMENT_ID_TAKEN", "A payment with this id already exists")
                return@tx toPayment(row)
            }
        }
        val paymentId = id ?: Ids.newId()
        PharmacySupplierPaymentsTable.insert {
            it[PharmacySupplierPaymentsTable.id] = paymentId
            it[PharmacySupplierPaymentsTable.clinicId] = clinicId
            it[PharmacySupplierPaymentsTable.supplierId] = supplierId
            it[PharmacySupplierPaymentsTable.amount] = round2(amount)
            it[PharmacySupplierPaymentsTable.method] = method?.trim()?.ifEmpty { null } ?: "cash"
            it[PharmacySupplierPaymentsTable.note] = note?.trim()?.ifEmpty { null }
            it[userName] = actor.userName
            it[createdAt] = clock().toString()
        }
        toPayment(PharmacySupplierPaymentsTable.selectAll().where { PharmacySupplierPaymentsTable.id eq paymentId }.single())
    }

    private fun balanceOf(row: ResultRow, entries: List<SupplierStatementEntry>): SupplierBalance {
        val credit = entries.filter { it.type == "credit_purchase" }.sumOf { it.amount }
        // Goods sent back count as paid: they come off what is owed.
        val paid = -entries.filter { it.type == "payment" || it.type == "supplier_return" }.sumOf { it.amount }
        return SupplierBalance(
            supplierId = row[PharmacySuppliersTable.id],
            name = row[PharmacySuppliersTable.name],
            phone = row[PharmacySuppliersTable.contactNumber],
            balance = round2(credit - paid),
            creditPurchases = round2(credit),
            paid = round2(paid),
            lastActivity = entries.maxOfOrNull { it.date },
        )
    }

    /** (supplierId, entry) for every receipt and payment. Cash receipts carry amount 0. */
    private fun entriesFor(clinicId: String, supplierId: String?): List<Pair<String, SupplierStatementEntry>> {
        val receipts = PharmacyTransactionsTable.selectAll().where {
            var cond = (PharmacyTransactionsTable.clinicId eq clinicId) and PharmacyTransactionsTable.supplierId.isNotNull() and
                (PharmacyTransactionsTable.type inList listOf("purchase", "supplier_return"))
            if (supplierId != null) cond = cond and (PharmacyTransactionsTable.supplierId eq supplierId)
            cond
        }.map { row ->
            val credit = row[PharmacyTransactionsTable.paymentMethod] == PharmacyStockService.CREDIT
            val total = row[PharmacyTransactionsTable.totalAmount]
            if (row[PharmacyTransactionsTable.type] == "supplier_return") {
                return@map row[PharmacyTransactionsTable.supplierId]!! to SupplierStatementEntry(
                    type = "supplier_return", id = row[PharmacyTransactionsTable.id], date = row[PharmacyTransactionsTable.createdAt],
                    amount = -total, invoiceNumber = null, note = row[PharmacyTransactionsTable.customerName],
                )
            }
            row[PharmacyTransactionsTable.supplierId]!! to SupplierStatementEntry(
                type = if (credit) "credit_purchase" else "cash_purchase",
                id = row[PharmacyTransactionsTable.id],
                date = row[PharmacyTransactionsTable.createdAt],
                amount = if (credit) total else 0.0,
                invoiceNumber = row[PharmacyTransactionsTable.invoiceNumber],
                note = if (credit) null else round2(total).toString(),
            )
        }
        val payments = PharmacySupplierPaymentsTable.selectAll().where {
            var cond = PharmacySupplierPaymentsTable.clinicId eq clinicId
            if (supplierId != null) cond = cond and (PharmacySupplierPaymentsTable.supplierId eq supplierId)
            cond
        }.map { row ->
            row[PharmacySupplierPaymentsTable.supplierId] to SupplierStatementEntry(
                type = "payment", id = row[PharmacySupplierPaymentsTable.id], date = row[PharmacySupplierPaymentsTable.createdAt],
                amount = -row[PharmacySupplierPaymentsTable.amount], invoiceNumber = null, note = row[PharmacySupplierPaymentsTable.note],
            )
        }
        return receipts + payments
    }

    private fun supplierRow(clinicId: String, supplierId: String): ResultRow {
        val row = PharmacySuppliersTable.selectAll().where { PharmacySuppliersTable.id eq supplierId }.singleOrNull()
        if (row == null || row[PharmacySuppliersTable.clinicId] != clinicId) throw AppException.NotFound("PHARMACY_SUPPLIER_NOT_FOUND", "Supplier not found")
        return row
    }

    private fun toPayment(row: ResultRow) = PharmacySupplierPayment(
        id = row[PharmacySupplierPaymentsTable.id],
        supplierId = row[PharmacySupplierPaymentsTable.supplierId],
        amount = row[PharmacySupplierPaymentsTable.amount],
        method = row[PharmacySupplierPaymentsTable.method],
        note = row[PharmacySupplierPaymentsTable.note],
        userName = row[PharmacySupplierPaymentsTable.userName],
        createdAt = row[PharmacySupplierPaymentsTable.createdAt],
    )
}

// ================================================================ cash shifts

/** Money that went through the pharmacy during a shift. */
data class ShiftSummary(
    val salesCount: Int,
    val cashSales: Double,
    val cardSales: Double,
    val creditSales: Double,
    val cashReturns: Double,
    val otherReturns: Double,
    val customerPayments: Double,
    val supplierPaymentsCash: Double,
    /** Deliveries paid on receipt during the shift. Shown only: they may not come from the drawer. */
    val cashPurchases: Double,
    /** opening + cash sales − cash returns + customer payments − cash paid to suppliers. */
    val expectedCash: Double,
)

data class PharmacyShift(
    val id: String,
    val openedAt: String,
    val openedBy: String?,
    val openingCash: Double,
    val closedAt: String?,
    val closedBy: String?,
    val countedCash: Double?,
    val expectedCash: Double?,
    val notes: String?,
    val summary: ShiftSummary,
) {
    /** Counted less expected: negative is a shortage. Null while the shift is open. */
    val difference: Double? get() = if (countedCash != null && expectedCash != null) Math.round((countedCash - expectedCash) * 100.0) / 100.0 else null
}

/**
 * The cash drawer's shifts ("الوردية"). One shift is open per clinic at a time. Its figures are
 * worked out from the transactions and payments recorded while it was open, so a sale sent late
 * from an offline device still lands in the shift that was open when the server received it.
 */
class PharmacyShiftService(private val database: Database, private val clock: () -> Instant = { Instant.now() }) {

    private suspend fun <T> tx(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    suspend fun current(clinicId: String): PharmacyShift? = tx {
        PharmacyShiftsTable.selectAll()
            .where { (PharmacyShiftsTable.clinicId eq clinicId) and PharmacyShiftsTable.closedAt.isNull() }
            .orderBy(PharmacyShiftsTable.openedAt, SortOrder.DESC)
            .firstOrNull()?.let(::toShift)
    }

    suspend fun list(clinicId: String, limit: Int = 60): List<PharmacyShift> = tx {
        PharmacyShiftsTable.selectAll().where { PharmacyShiftsTable.clinicId eq clinicId }
            .orderBy(PharmacyShiftsTable.openedAt, SortOrder.DESC)
            .limit(limit.coerceIn(1, 500))
            .map(::toShift)
    }

    suspend fun open(clinicId: String, actor: StockActor, openingCash: Double, id: String? = null): PharmacyShift = tx {
        if (openingCash < 0) throw AppException.Validation("PHARMACY_SHIFT_CASH_INVALID", "Opening cash can't be negative")
        if (id != null) {
            PharmacyShiftsTable.selectAll().where { PharmacyShiftsTable.id eq id }.singleOrNull()?.let { row ->
                if (row[PharmacyShiftsTable.clinicId] != clinicId) throw AppException.Conflict("PHARMACY_SHIFT_ID_TAKEN", "A shift with this id already exists")
                return@tx toShift(row)
            }
        }
        val open = PharmacyShiftsTable.selectAll()
            .where { (PharmacyShiftsTable.clinicId eq clinicId) and PharmacyShiftsTable.closedAt.isNull() }.firstOrNull()
        if (open != null) throw AppException.Conflict("PHARMACY_SHIFT_ALREADY_OPEN", "A shift is already open")
        val shiftId = id ?: Ids.newId()
        PharmacyShiftsTable.insert {
            it[PharmacyShiftsTable.id] = shiftId
            it[PharmacyShiftsTable.clinicId] = clinicId
            it[openedAt] = clock().toString()
            it[openedBy] = actor.userName
            it[PharmacyShiftsTable.openingCash] = round2(openingCash)
        }
        toShift(PharmacyShiftsTable.selectAll().where { PharmacyShiftsTable.id eq shiftId }.single())
    }

    /** Closing twice (a retried request) returns the shift as it was closed the first time. */
    suspend fun close(clinicId: String, actor: StockActor, shiftId: String, countedCash: Double, notes: String?): PharmacyShift = tx {
        val row = PharmacyShiftsTable.selectAll().where { PharmacyShiftsTable.id eq shiftId }.singleOrNull()
        if (row == null || row[PharmacyShiftsTable.clinicId] != clinicId) throw AppException.NotFound("PHARMACY_SHIFT_NOT_FOUND", "Shift not found")
        if (row[PharmacyShiftsTable.closedAt] != null) return@tx toShift(row)
        if (countedCash < 0) throw AppException.Validation("PHARMACY_SHIFT_CASH_INVALID", "Counted cash can't be negative")
        val at = clock().toString()
        val summary = summarize(clinicId, row[PharmacyShiftsTable.openedAt], at, row[PharmacyShiftsTable.openingCash])
        PharmacyShiftsTable.update({ PharmacyShiftsTable.id eq shiftId }) {
            it[closedAt] = at
            it[closedBy] = actor.userName
            it[PharmacyShiftsTable.countedCash] = round2(countedCash)
            it[expectedCash] = summary.expectedCash
            it[PharmacyShiftsTable.summary] = summaryJson(summary)
            it[PharmacyShiftsTable.notes] = notes?.trim()?.ifEmpty { null }
        }
        toShift(PharmacyShiftsTable.selectAll().where { PharmacyShiftsTable.id eq shiftId }.single())
    }

    private fun toShift(row: ResultRow): PharmacyShift {
        val closedAt = row[PharmacyShiftsTable.closedAt]
        val summary = if (closedAt != null) {
            row[PharmacyShiftsTable.summary]?.let(::parseSummary)
                ?: summarize(row[PharmacyShiftsTable.clinicId], row[PharmacyShiftsTable.openedAt], closedAt, row[PharmacyShiftsTable.openingCash])
        } else {
            summarize(row[PharmacyShiftsTable.clinicId], row[PharmacyShiftsTable.openedAt], null, row[PharmacyShiftsTable.openingCash])
        }
        return PharmacyShift(
            id = row[PharmacyShiftsTable.id],
            openedAt = row[PharmacyShiftsTable.openedAt],
            openedBy = row[PharmacyShiftsTable.openedBy],
            openingCash = row[PharmacyShiftsTable.openingCash],
            closedAt = closedAt,
            closedBy = row[PharmacyShiftsTable.closedBy],
            countedCash = row[PharmacyShiftsTable.countedCash],
            expectedCash = row[PharmacyShiftsTable.expectedCash] ?: if (closedAt == null) null else summary.expectedCash,
            notes = row[PharmacyShiftsTable.notes],
            summary = summary,
        )
    }

    private fun summarize(clinicId: String, from: String, to: String?, openingCash: Double): ShiftSummary {
        val start = Instant.parse(from)
        val end = to?.let(Instant::parse)
        fun inShift(at: String): Boolean {
            val t = runCatching { Instant.parse(at) }.getOrNull() ?: return false
            return !t.isBefore(start) && (end == null || t.isBefore(end))
        }
        // Coarse filter by day in SQL, exact one here (ISO strings of different precision don't sort exactly).
        val day = from.take(10)
        val txs = PharmacyTransactionsTable.selectAll()
            .where { (PharmacyTransactionsTable.clinicId eq clinicId) and (PharmacyTransactionsTable.createdAt greaterEq day) }
            .filter { inShift(it[PharmacyTransactionsTable.createdAt]) }
        var salesCount = 0
        var cashSales = 0.0; var cardSales = 0.0; var creditSales = 0.0
        var cashReturns = 0.0; var otherReturns = 0.0; var cashPurchases = 0.0
        txs.forEach { row ->
            val total = row[PharmacyTransactionsTable.totalAmount]
            val method = row[PharmacyTransactionsTable.paymentMethod]
            when (row[PharmacyTransactionsTable.type]) {
                "sale" -> {
                    salesCount++
                    when (method) {
                        PharmacyStockService.CREDIT -> creditSales += total
                        "card" -> cardSales += total
                        else -> cashSales += total
                    }
                }
                "return", "refund" -> if (method == null || method == "cash") cashReturns += total else otherReturns += total
                "purchase" -> if (method != PharmacyStockService.CREDIT) cashPurchases += total
            }
        }
        val customerPayments = PharmacyCustomerPaymentsTable.selectAll()
            .where { (PharmacyCustomerPaymentsTable.clinicId eq clinicId) and (PharmacyCustomerPaymentsTable.createdAt greaterEq day) }
            .filter { inShift(it[PharmacyCustomerPaymentsTable.createdAt]) }
            .sumOf { it[PharmacyCustomerPaymentsTable.amount] }
        val supplierCash = PharmacySupplierPaymentsTable.selectAll()
            .where { (PharmacySupplierPaymentsTable.clinicId eq clinicId) and (PharmacySupplierPaymentsTable.createdAt greaterEq day) }
            .filter { inShift(it[PharmacySupplierPaymentsTable.createdAt]) && it[PharmacySupplierPaymentsTable.method] == "cash" }
            .sumOf { it[PharmacySupplierPaymentsTable.amount] }
        return ShiftSummary(
            salesCount = salesCount,
            cashSales = round2(cashSales),
            cardSales = round2(cardSales),
            creditSales = round2(creditSales),
            cashReturns = round2(cashReturns),
            otherReturns = round2(otherReturns),
            customerPayments = round2(customerPayments),
            supplierPaymentsCash = round2(supplierCash),
            cashPurchases = round2(cashPurchases),
            expectedCash = round2(openingCash + cashSales - cashReturns + customerPayments - supplierCash),
        )
    }

    private fun summaryJson(s: ShiftSummary) = jsonObject(
        "salesCount" to s.salesCount, "cashSales" to s.cashSales, "cardSales" to s.cardSales, "creditSales" to s.creditSales,
        "cashReturns" to s.cashReturns, "otherReturns" to s.otherReturns, "customerPayments" to s.customerPayments,
        "supplierPaymentsCash" to s.supplierPaymentsCash, "cashPurchases" to s.cashPurchases, "expectedCash" to s.expectedCash,
    )

    private fun parseSummary(json: String): ShiftSummary? = runCatching {
        val values = Regex("\"(\\w+)\":(-?[0-9.Ee+-]+)").findAll(json).associate { it.groupValues[1] to it.groupValues[2].toDouble() }
        fun d(k: String) = values[k] ?: 0.0
        ShiftSummary(
            salesCount = d("salesCount").toInt(), cashSales = d("cashSales"), cardSales = d("cardSales"), creditSales = d("creditSales"),
            cashReturns = d("cashReturns"), otherReturns = d("otherReturns"), customerPayments = d("customerPayments"),
            supplierPaymentsCash = d("supplierPaymentsCash"), cashPurchases = d("cashPurchases"), expectedCash = d("expectedCash"),
        )
    }.getOrNull()
}

private fun round2(v: Double) = Math.round(v * 100.0) / 100.0
