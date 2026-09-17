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

class ExposedQueueWindowRepository(private val database: Database) : QueueWindowRepository {

    override suspend fun insert(window: QueueWindow) {
        query {
            QueueWindowsTable.insert {
                it[id] = window.id
                it[clinicId] = window.clinicId
                it[name] = window.name
                it[sortOrder] = window.sortOrder
                it[status] = window.status
                it[statusNote] = window.statusNote
                it[currentEntryId] = window.currentEntryId
                it[createdAt] = window.createdAt
                it[updatedAt] = window.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): QueueWindow? = query {
        QueueWindowsTable.selectAll().where { QueueWindowsTable.id eq id }.map(::toWindow).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<QueueWindow> = query {
        QueueWindowsTable.selectAll()
            .where { QueueWindowsTable.clinicId eq clinicId }
            .orderBy(QueueWindowsTable.sortOrder, SortOrder.ASC)
            .map(::toWindow)
    }

    override suspend fun update(window: QueueWindow) {
        query {
            QueueWindowsTable.update({ QueueWindowsTable.id eq window.id }) {
                it[name] = window.name
                it[sortOrder] = window.sortOrder
                it[status] = window.status
                it[statusNote] = window.statusNote
                it[currentEntryId] = window.currentEntryId
                it[updatedAt] = window.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query { QueueWindowsTable.deleteWhere { QueueWindowsTable.id eq id } }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toWindow(row: ResultRow) = QueueWindow(
        id = row[QueueWindowsTable.id],
        clinicId = row[QueueWindowsTable.clinicId],
        name = row[QueueWindowsTable.name],
        sortOrder = row[QueueWindowsTable.sortOrder],
        status = row[QueueWindowsTable.status],
        statusNote = row[QueueWindowsTable.statusNote],
        currentEntryId = row[QueueWindowsTable.currentEntryId],
        createdAt = row[QueueWindowsTable.createdAt],
        updatedAt = row[QueueWindowsTable.updatedAt],
    )
}
