package com.tabhost.server.patients.safety

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedHealthSafetyCheckRepository(private val database: Database) : HealthSafetyCheckRepository {

    override suspend fun insert(check: HealthSafetyCheck) {
        query {
            HealthSafetyChecksTable.insert {
                it[id] = check.id
                it[patientId] = check.patientId
                it[checkDate] = check.checkDate
                it[result] = check.result.name
                it[checkedByUserId] = check.checkedByUserId
                it[notes] = check.notes
                it[medicalFlags] = check.medicalFlags.joinToString(",")
                it[createdAt] = check.createdAt
            }
        }
    }

    override suspend fun listForPatient(patientId: String): List<HealthSafetyCheck> = query {
        HealthSafetyChecksTable.selectAll()
            .where { HealthSafetyChecksTable.patientId eq patientId }
            .orderBy(HealthSafetyChecksTable.createdAt, SortOrder.DESC)
            .map(::toCheck)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toCheck(row: ResultRow) = HealthSafetyCheck(
        id = row[HealthSafetyChecksTable.id],
        patientId = row[HealthSafetyChecksTable.patientId],
        checkDate = row[HealthSafetyChecksTable.checkDate],
        result = HealthSafetyResult.valueOf(row[HealthSafetyChecksTable.result]),
        checkedByUserId = row[HealthSafetyChecksTable.checkedByUserId],
        notes = row[HealthSafetyChecksTable.notes],
        medicalFlags = row[HealthSafetyChecksTable.medicalFlags].split(",").filter { it.isNotBlank() },
        createdAt = row[HealthSafetyChecksTable.createdAt],
    )
}
