package com.clinicsystem.pharmacy

import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

/** Setting keys every device of a pharmacy shares. */
object PharmacySettingKeys {
    /** Dinars per US dollar, for prices bought in dollars. */
    const val USD_RATE = "usd_rate"
    /** A customer earns one point per this much spent; 0 or missing turns points off. */
    const val LOYALTY_PER_AMOUNT = "loyalty_per_amount"
    /** What one point takes off a bill when spent. */
    const val LOYALTY_POINT_VALUE = "loyalty_point_value"

    val all = setOf(USD_RATE, LOYALTY_PER_AMOUNT, LOYALTY_POINT_VALUE)

    /**
     * A doctor's share of the dental clinic's income, in percent: `doctor_pct_<userId>`.
     * Kept here so every device of the clinic sees the same percentages without a new table.
     */
    const val DOCTOR_PERCENT_PREFIX = "doctor_pct_"
    // The key column holds 64 characters, so the account id after the prefix can be 53 at most.
    private val doctorKey = Regex("^doctor_pct_[A-Za-z0-9_.@:-]{1,53}$")

    /**
     * The dental clinic's saved services and their prices, as one JSON list, so every device of the
     * clinic sees the same list. Older servers dropped this key, so the list stayed on one device.
     */
    const val DENTAL_SERVICES = "dental_services"

    fun isAllowed(key: String): Boolean = key in all || key == DENTAL_SERVICES || doctorKey.matches(key)
}

data class LoyaltyEntry(val id: String, val points: Int, val referenceId: String?, val note: String?, val createdAt: String)

class PharmacySettingsService(private val database: Database, private val clock: () -> Instant = { Instant.now() }) {

    private suspend fun <T> tx(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    suspend fun all(clinicId: String): Map<String, String> = tx {
        PharmacySettingsTable.selectAll().where { PharmacySettingsTable.clinicId eq clinicId }
            .associate { it[PharmacySettingsTable.key] to it[PharmacySettingsTable.value] }
    }

    /** Saves the given keys; an empty value removes the setting. Unknown keys are ignored. */
    suspend fun save(clinicId: String, values: Map<String, String?>): Map<String, String> {
        tx {
            val at = clock().toString()
            values.filterKeys { PharmacySettingKeys.isAllowed(it) }.forEach { (key, raw) ->
                val value = raw?.trim().orEmpty()
                val exists = PharmacySettingsTable.selectAll()
                    .where { (PharmacySettingsTable.clinicId eq clinicId) and (PharmacySettingsTable.key eq key) }.any()
                when {
                    value.isEmpty() && exists -> PharmacySettingsTable.deleteWhere {
                        (PharmacySettingsTable.clinicId eq clinicId) and (PharmacySettingsTable.key eq key)
                    }
                    value.isEmpty() -> Unit
                    exists -> PharmacySettingsTable.update({ (PharmacySettingsTable.clinicId eq clinicId) and (PharmacySettingsTable.key eq key) }) {
                        it[PharmacySettingsTable.value] = value
                        it[updatedAt] = at
                    }
                    else -> PharmacySettingsTable.insert {
                        it[PharmacySettingsTable.clinicId] = clinicId
                        it[PharmacySettingsTable.key] = key
                        it[PharmacySettingsTable.value] = value
                        it[updatedAt] = at
                    }
                }
            }
        }
        return all(clinicId)
    }

    suspend fun loyaltyHistory(clinicId: String, customerId: String): List<LoyaltyEntry> = tx {
        PharmacyLoyaltyEntriesTable.selectAll()
            .where { (PharmacyLoyaltyEntriesTable.clinicId eq clinicId) and (PharmacyLoyaltyEntriesTable.customerId eq customerId) }
            .orderBy(PharmacyLoyaltyEntriesTable.createdAt, SortOrder.ASC)
            .map {
                LoyaltyEntry(
                    it[PharmacyLoyaltyEntriesTable.id], it[PharmacyLoyaltyEntriesTable.points], it[PharmacyLoyaltyEntriesTable.referenceId],
                    it[PharmacyLoyaltyEntriesTable.note], it[PharmacyLoyaltyEntriesTable.createdAt],
                )
            }
    }
}

// ---------------------------------------------------------------- helpers (inside a transaction)

internal fun settingValue(clinicId: String, key: String): String? =
    PharmacySettingsTable.selectAll()
        .where { (PharmacySettingsTable.clinicId eq clinicId) and (PharmacySettingsTable.key eq key) }
        .singleOrNull()?.get(PharmacySettingsTable.value)

/** Points earned on [amount] under the clinic's rule; 0 when points are off. */
internal fun loyaltyPointsFor(clinicId: String, amount: Double): Int {
    val per = settingValue(clinicId, PharmacySettingKeys.LOYALTY_PER_AMOUNT)?.toDoubleOrNull() ?: return 0
    if (per <= 0 || amount <= 0) return 0
    return Math.floor(amount / per).toInt()
}

internal fun loyaltyBalance(clinicId: String, customerId: String): Int =
    PharmacyLoyaltyEntriesTable.selectAll()
        .where { (PharmacyLoyaltyEntriesTable.clinicId eq clinicId) and (PharmacyLoyaltyEntriesTable.customerId eq customerId) }
        .sumOf { it[PharmacyLoyaltyEntriesTable.points] }

internal fun loyaltyBalances(clinicId: String): Map<String, Int> =
    PharmacyLoyaltyEntriesTable.selectAll().where { PharmacyLoyaltyEntriesTable.clinicId eq clinicId }
        .groupBy { it[PharmacyLoyaltyEntriesTable.customerId] }
        .mapValues { (_, rows) -> rows.sumOf { it[PharmacyLoyaltyEntriesTable.points] } }

internal fun insertLoyalty(clinicId: String, id: String, customerId: String, points: Int, referenceId: String?, note: String?, at: String) {
    if (PharmacyLoyaltyEntriesTable.selectAll().where { PharmacyLoyaltyEntriesTable.id eq id }.any()) return
    PharmacyLoyaltyEntriesTable.insert {
        it[PharmacyLoyaltyEntriesTable.id] = id
        it[PharmacyLoyaltyEntriesTable.clinicId] = clinicId
        it[PharmacyLoyaltyEntriesTable.customerId] = customerId
        it[PharmacyLoyaltyEntriesTable.points] = points
        it[PharmacyLoyaltyEntriesTable.referenceId] = referenceId
        it[PharmacyLoyaltyEntriesTable.note] = note
        it[createdAt] = at
    }
}
