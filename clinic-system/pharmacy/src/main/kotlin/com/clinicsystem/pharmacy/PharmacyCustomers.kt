package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.isNotNull
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

/** A customer the pharmacy sells to on credit ("آجل"). */
data class PharmacyCustomer(
    val id: String,
    val clinicId: String,
    val name: String,
    val phone: String?,
    val notes: String?,
    /** Most the customer may owe; null for no limit. */
    val creditLimit: Double?,
    val createdAt: String,
    val updatedAt: String,
)

data class PharmacyCustomerPayment(
    val id: String,
    val customerId: String,
    val amount: Double,
    val note: String?,
    /** The sale this was paid with, for a part payment made at the counter. */
    val referenceId: String?,
    val userName: String?,
    val createdAt: String,
)

data class CustomerBalance(val customer: PharmacyCustomer, val balance: Double, val lastActivity: String?, val points: Int = 0)

/** One line of a customer's account. [amount] is positive when it adds to what they owe. */
data class CustomerStatementEntry(
    val type: String,
    val id: String,
    val date: String,
    val amount: Double,
    val invoiceNumber: String?,
    val note: String?,
)

data class CustomerStatement(val customer: PharmacyCustomer, val balance: Double, val entries: List<CustomerStatementEntry>, val points: Int = 0)

class PharmacyCustomerService(private val database: Database, private val clock: () -> Instant = { Instant.now() }) {

    private suspend fun <T> tx(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    suspend fun list(clinicId: String): List<CustomerBalance> = tx {
        val customers = PharmacyCustomersTable.selectAll().where { PharmacyCustomersTable.clinicId eq clinicId }.map(::toCustomer)
        val entries = entriesFor(clinicId, null).groupBy { it.first }
        val points = loyaltyBalances(clinicId)
        customers.map { c ->
            val mine = entries[c.id].orEmpty().map { it.second }
            CustomerBalance(c, round2(mine.sumOf { it.amount }), mine.maxOfOrNull { it.date }, points[c.id] ?: 0)
        }.sortedWith(compareByDescending<CustomerBalance> { it.balance }.thenBy { it.customer.name })
    }

    suspend fun statement(clinicId: String, customerId: String): CustomerStatement = tx {
        val customer = customerInClinic(clinicId, customerId)
        val entries = entriesFor(clinicId, customerId).map { it.second }.sortedBy { it.date }
        CustomerStatement(customer, round2(entries.sumOf { it.amount }), entries, loyaltyBalance(clinicId, customerId))
    }

    suspend fun create(clinicId: String, name: String, phone: String?, notes: String?, creditLimit: Double?, id: String? = null): PharmacyCustomer = tx {
        val clean = name.trim()
        if (clean.isEmpty()) throw AppException.Validation("PHARMACY_CUSTOMER_NAME_REQUIRED", "Customer name is required")
        if (id != null) {
            PharmacyCustomersTable.selectAll().where { PharmacyCustomersTable.id eq id }.singleOrNull()?.let { row ->
                val existing = toCustomer(row)
                if (existing.clinicId != clinicId) throw AppException.Conflict("PHARMACY_CUSTOMER_ID_TAKEN", "A customer with this id already exists")
                return@tx existing
            }
        }
        val at = clock().toString()
        val customer = PharmacyCustomer(id ?: Ids.newId(), clinicId, clean, phone?.trim()?.ifEmpty { null }, notes?.trim()?.ifEmpty { null }, creditLimit, at, at)
        PharmacyCustomersTable.insert {
            it[PharmacyCustomersTable.id] = customer.id
            it[PharmacyCustomersTable.clinicId] = clinicId
            it[PharmacyCustomersTable.name] = customer.name
            it[PharmacyCustomersTable.phone] = customer.phone
            it[PharmacyCustomersTable.notes] = customer.notes
            it[PharmacyCustomersTable.creditLimit] = customer.creditLimit
            it[createdAt] = at
            it[updatedAt] = at
        }
        customer
    }

    suspend fun update(clinicId: String, customerId: String, name: String, phone: String?, notes: String?, creditLimit: Double?): PharmacyCustomer = tx {
        val before = customerInClinic(clinicId, customerId)
        val clean = name.trim()
        if (clean.isEmpty()) throw AppException.Validation("PHARMACY_CUSTOMER_NAME_REQUIRED", "Customer name is required")
        val at = clock().toString()
        PharmacyCustomersTable.update({ PharmacyCustomersTable.id eq customerId }) {
            it[PharmacyCustomersTable.name] = clean
            it[PharmacyCustomersTable.phone] = phone?.trim()?.ifEmpty { null }
            it[PharmacyCustomersTable.notes] = notes?.trim()?.ifEmpty { null }
            it[PharmacyCustomersTable.creditLimit] = creditLimit
            it[updatedAt] = at
        }
        before.copy(name = clean, phone = phone?.trim()?.ifEmpty { null }, notes = notes?.trim()?.ifEmpty { null }, creditLimit = creditLimit, updatedAt = at)
    }

    /** Only a customer who owes nothing can be removed, so no debt is lost by accident. */
    suspend fun delete(clinicId: String, customerId: String) = tx {
        customerInClinic(clinicId, customerId)
        val balance = round2(entriesFor(clinicId, customerId).sumOf { it.second.amount })
        if (balance != 0.0) throw AppException.Conflict("PHARMACY_CUSTOMER_HAS_BALANCE", "This customer still has a balance of $balance")
        PharmacyCustomersTable.deleteWhere { PharmacyCustomersTable.id eq customerId }
    }

    suspend fun addPayment(clinicId: String, actor: StockActor, customerId: String, amount: Double, note: String?, id: String? = null): PharmacyCustomerPayment = tx {
        customerInClinic(clinicId, customerId)
        if (amount <= 0) throw AppException.Validation("PHARMACY_PAYMENT_INVALID", "Payment must be greater than zero")
        if (id != null) {
            PharmacyCustomerPaymentsTable.selectAll().where { PharmacyCustomerPaymentsTable.id eq id }.singleOrNull()?.let { row ->
                if (row[PharmacyCustomerPaymentsTable.clinicId] != clinicId) throw AppException.Conflict("PHARMACY_PAYMENT_ID_TAKEN", "A payment with this id already exists")
                return@tx toPayment(row)
            }
        }
        val paymentId = id ?: Ids.newId()
        val at = clock().toString()
        insertPayment(clinicId, paymentId, customerId, amount, note?.trim()?.ifEmpty { null }, null, actor, at)
        toPayment(PharmacyCustomerPaymentsTable.selectAll().where { PharmacyCustomerPaymentsTable.id eq paymentId }.single())
    }

    /** (customerId, entry) for every credit sale, credit return and payment. */
    private fun entriesFor(clinicId: String, customerId: String?): List<Pair<String, CustomerStatementEntry>> {
        val txs = PharmacyTransactionsTable.selectAll().where {
            var cond = (PharmacyTransactionsTable.clinicId eq clinicId) and PharmacyTransactionsTable.customerId.isNotNull() and
                (PharmacyTransactionsTable.paymentMethod eq PharmacyStockService.CREDIT)
            if (customerId != null) cond = cond and (PharmacyTransactionsTable.customerId eq customerId)
            cond
        }.mapNotNull { row ->
            val type = row[PharmacyTransactionsTable.type]
            val sign = when (type) { "sale" -> 1.0; "return" -> -1.0; else -> return@mapNotNull null }
            row[PharmacyTransactionsTable.customerId]!! to CustomerStatementEntry(
                type = type, id = row[PharmacyTransactionsTable.id], date = row[PharmacyTransactionsTable.createdAt],
                amount = sign * row[PharmacyTransactionsTable.totalAmount], invoiceNumber = row[PharmacyTransactionsTable.invoiceNumber], note = null,
            )
        }
        val payments = PharmacyCustomerPaymentsTable.selectAll().where {
            var cond = PharmacyCustomerPaymentsTable.clinicId eq clinicId
            if (customerId != null) cond = cond and (PharmacyCustomerPaymentsTable.customerId eq customerId)
            cond
        }.map { row ->
            row[PharmacyCustomerPaymentsTable.customerId] to CustomerStatementEntry(
                type = "payment", id = row[PharmacyCustomerPaymentsTable.id], date = row[PharmacyCustomerPaymentsTable.createdAt],
                amount = -row[PharmacyCustomerPaymentsTable.amount], invoiceNumber = null, note = row[PharmacyCustomerPaymentsTable.note],
            )
        }
        return txs + payments
    }

    private fun customerInClinic(clinicId: String, customerId: String): PharmacyCustomer {
        val row = PharmacyCustomersTable.selectAll().where { PharmacyCustomersTable.id eq customerId }.singleOrNull()
        val customer = row?.let(::toCustomer)
        if (customer == null || customer.clinicId != clinicId) throw AppException.NotFound("PHARMACY_CUSTOMER_NOT_FOUND", "Customer not found")
        return customer
    }

    companion object {
        fun toCustomer(row: ResultRow) = PharmacyCustomer(
            id = row[PharmacyCustomersTable.id],
            clinicId = row[PharmacyCustomersTable.clinicId],
            name = row[PharmacyCustomersTable.name],
            phone = row[PharmacyCustomersTable.phone],
            notes = row[PharmacyCustomersTable.notes],
            creditLimit = row[PharmacyCustomersTable.creditLimit],
            createdAt = row[PharmacyCustomersTable.createdAt],
            updatedAt = row[PharmacyCustomersTable.updatedAt],
        )

        private fun toPayment(row: ResultRow) = PharmacyCustomerPayment(
            id = row[PharmacyCustomerPaymentsTable.id],
            customerId = row[PharmacyCustomerPaymentsTable.customerId],
            amount = row[PharmacyCustomerPaymentsTable.amount],
            note = row[PharmacyCustomerPaymentsTable.note],
            referenceId = row[PharmacyCustomerPaymentsTable.referenceId],
            userName = row[PharmacyCustomerPaymentsTable.userName],
            createdAt = row[PharmacyCustomerPaymentsTable.createdAt],
        )

        private fun round2(v: Double) = Math.round(v * 100.0) / 100.0
    }
}
