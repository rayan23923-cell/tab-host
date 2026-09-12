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

class ExposedMedicalHistoryRepository(private val database: Database) : MedicalHistoryRepository {

    override suspend fun insert(entry: MedicalHistoryEntry) {
        query {
            MedicalHistoryTable.insert {
                it[id] = entry.id
                it[patientId] = entry.patientId
                it[diagnosis] = entry.diagnosis
                it[diagnosedAt] = entry.diagnosedAt
                it[notes] = entry.notes
                it[recordedAt] = entry.recordedAt
            }
        }
    }

    override suspend fun listForPatient(patientId: String): List<MedicalHistoryEntry> = query {
        MedicalHistoryTable.selectAll()
            .where { MedicalHistoryTable.patientId eq patientId }
            .orderBy(MedicalHistoryTable.recordedAt, SortOrder.DESC)
            .map(::toEntry)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toEntry(row: ResultRow) = MedicalHistoryEntry(
        id = row[MedicalHistoryTable.id],
        patientId = row[MedicalHistoryTable.patientId],
        diagnosis = row[MedicalHistoryTable.diagnosis],
        diagnosedAt = row[MedicalHistoryTable.diagnosedAt],
        notes = row[MedicalHistoryTable.notes],
        recordedAt = row[MedicalHistoryTable.recordedAt],
    )
}
