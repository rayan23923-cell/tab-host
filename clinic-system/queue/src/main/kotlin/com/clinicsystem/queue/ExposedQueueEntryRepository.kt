package com.clinicsystem.queue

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

class ExposedQueueEntryRepository(private val database: Database) : QueueEntryRepository {

    override suspend fun insert(entry: QueueEntry) {
        query {
            QueueEntriesTable.insert {
                it[id] = entry.id
                it[clinicId] = entry.clinicId
                it[patientName] = entry.patientName
                it[serviceType] = entry.serviceType
                it[timestamp] = entry.timestamp
                it[sequenceNumber] = entry.sequenceNumber
                it[isCalled] = entry.isCalled
                it[windowId] = entry.windowId
                it[base64Audio] = entry.base64Audio
                it[createdAt] = entry.createdAt
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): QueueEntry? = query {
        QueueEntriesTable.selectAll().where { QueueEntriesTable.id eq id }.map(::toEntry).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<QueueEntry> = query {
        QueueEntriesTable.selectAll()
            .where { QueueEntriesTable.clinicId eq clinicId }
            .orderBy(QueueEntriesTable.sequenceNumber, SortOrder.ASC)
            .map(::toEntry)
    }

    override suspend fun update(entry: QueueEntry) {
        query {
            QueueEntriesTable.update({ QueueEntriesTable.id eq entry.id }) {
                it[patientName] = entry.patientName
                it[serviceType] = entry.serviceType
                it[timestamp] = entry.timestamp
                it[sequenceNumber] = entry.sequenceNumber
                it[isCalled] = entry.isCalled
                it[windowId] = entry.windowId
                it[base64Audio] = entry.base64Audio
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query { QueueEntriesTable.deleteWhere { QueueEntriesTable.id eq id } }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toEntry(row: ResultRow) = QueueEntry(
        id = row[QueueEntriesTable.id],
        clinicId = row[QueueEntriesTable.clinicId],
        patientName = row[QueueEntriesTable.patientName],
        serviceType = row[QueueEntriesTable.serviceType],
        timestamp = row[QueueEntriesTable.timestamp],
        sequenceNumber = row[QueueEntriesTable.sequenceNumber],
        isCalled = row[QueueEntriesTable.isCalled],
        windowId = row[QueueEntriesTable.windowId],
        base64Audio = row[QueueEntriesTable.base64Audio],
        createdAt = row[QueueEntriesTable.createdAt],
        updatedAt = row[QueueEntriesTable.updatedAt],
    )
}
