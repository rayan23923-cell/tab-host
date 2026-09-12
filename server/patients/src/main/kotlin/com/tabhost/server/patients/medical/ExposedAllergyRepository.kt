package com.tabhost.server.patients.medical

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedAllergyRepository(private val database: Database) : AllergyRepository {

    override suspend fun insert(entry: AllergyEntry) {
        query {
            AllergiesTable.insert {
                it[id] = entry.id
                it[patientId] = entry.patientId
                it[allergen] = entry.allergen
                it[severity] = entry.severity.name
                it[reaction] = entry.reaction
                it[recordedAt] = entry.recordedAt
            }
        }
    }

    override suspend fun listForPatient(patientId: String): List<AllergyEntry> = query {
        AllergiesTable.selectAll()
            .where { AllergiesTable.patientId eq patientId }
            .orderBy(AllergiesTable.recordedAt, SortOrder.DESC)
            .map(::toEntry)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toEntry(row: ResultRow) = AllergyEntry(
        id = row[AllergiesTable.id],
        patientId = row[AllergiesTable.patientId],
        allergen = row[AllergiesTable.allergen],
        severity = AllergySeverity.valueOf(row[AllergiesTable.severity]),
        reaction = row[AllergiesTable.reaction],
        recordedAt = row[AllergiesTable.recordedAt],
    )
}
