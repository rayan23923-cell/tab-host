package com.clinicsystem.finance

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedCostEntryRepository(private val database: Database) : CostEntryRepository {

    override suspend fun insert(entry: CostEntry) {
        query {
            CostEntriesTable.insert {
                it[id] = entry.id
                it[clinicId] = entry.clinicId
                it[patientId] = entry.patientId
                it[serviceName] = entry.serviceName
                it[totalAmount] = entry.totalAmount
                it[paidAmount] = entry.paidAmount
                it[date] = entry.date
                it[department] = entry.department
                it[doctorId] = entry.doctorId
                it[technicianId] = entry.technicianId
                it[isDevice] = entry.isDevice
                it[isMaterial] = entry.isMaterial
                it[createdAt] = entry.createdAt
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): CostEntry? = query {
        CostEntriesTable.selectAll().where { CostEntriesTable.id eq id }.map(::toEntry).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<CostEntry> = query {
        CostEntriesTable.selectAll()
            .where { CostEntriesTable.clinicId eq clinicId }
            .orderBy(CostEntriesTable.date, SortOrder.DESC)
            .map(::toEntry)
    }

    override suspend fun update(entry: CostEntry) {
        query {
            CostEntriesTable.update({ CostEntriesTable.id eq entry.id }) {
                it[patientId] = entry.patientId
                it[serviceName] = entry.serviceName
                it[totalAmount] = entry.totalAmount
                it[paidAmount] = entry.paidAmount
                it[date] = entry.date
                it[department] = entry.department
                it[doctorId] = entry.doctorId
                it[technicianId] = entry.technicianId
                it[isDevice] = entry.isDevice
                it[isMaterial] = entry.isMaterial
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query { CostEntriesTable.deleteWhere { CostEntriesTable.id eq id } }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toEntry(row: ResultRow) = CostEntry(
        id = row[CostEntriesTable.id],
        clinicId = row[CostEntriesTable.clinicId],
        patientId = row[CostEntriesTable.patientId],
        serviceName = row[CostEntriesTable.serviceName],
        totalAmount = row[CostEntriesTable.totalAmount],
        paidAmount = row[CostEntriesTable.paidAmount],
        date = row[CostEntriesTable.date],
        department = row[CostEntriesTable.department],
        doctorId = row[CostEntriesTable.doctorId],
        technicianId = row[CostEntriesTable.technicianId],
        isDevice = row[CostEntriesTable.isDevice],
        isMaterial = row[CostEntriesTable.isMaterial],
        createdAt = row[CostEntriesTable.createdAt],
        updatedAt = row[CostEntriesTable.updatedAt],
    )
}
