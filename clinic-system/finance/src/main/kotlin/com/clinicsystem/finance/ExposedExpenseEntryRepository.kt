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

class ExposedExpenseEntryRepository(private val database: Database) : ExpenseEntryRepository {

    override suspend fun insert(entry: ExpenseEntry) {
        query {
            ExpenseEntriesTable.insert {
                it[id] = entry.id
                it[clinicId] = entry.clinicId
                it[description] = entry.description
                it[amount] = entry.amount
                it[date] = entry.date
                it[category] = entry.category
                it[paymentMethod] = entry.paymentMethod
                it[notes] = entry.notes
                it[attachmentPathsJson] = entry.attachmentPathsJson
                it[department] = entry.department
                it[staffId] = entry.staffId
                it[createdAt] = entry.createdAt
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): ExpenseEntry? = query {
        ExpenseEntriesTable.selectAll().where { ExpenseEntriesTable.id eq id }.map(::toEntry).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<ExpenseEntry> = query {
        ExpenseEntriesTable.selectAll()
            .where { ExpenseEntriesTable.clinicId eq clinicId }
            .orderBy(ExpenseEntriesTable.date, SortOrder.DESC)
            .map(::toEntry)
    }

    override suspend fun update(entry: ExpenseEntry) {
        query {
            ExpenseEntriesTable.update({ ExpenseEntriesTable.id eq entry.id }) {
                it[description] = entry.description
                it[amount] = entry.amount
                it[date] = entry.date
                it[category] = entry.category
                it[paymentMethod] = entry.paymentMethod
                it[notes] = entry.notes
                it[attachmentPathsJson] = entry.attachmentPathsJson
                it[department] = entry.department
                it[staffId] = entry.staffId
                it[updatedAt] = entry.updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query { ExpenseEntriesTable.deleteWhere { ExpenseEntriesTable.id eq id } }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toEntry(row: ResultRow) = ExpenseEntry(
        id = row[ExpenseEntriesTable.id],
        clinicId = row[ExpenseEntriesTable.clinicId],
        description = row[ExpenseEntriesTable.description],
        amount = row[ExpenseEntriesTable.amount],
        date = row[ExpenseEntriesTable.date],
        category = row[ExpenseEntriesTable.category],
        paymentMethod = row[ExpenseEntriesTable.paymentMethod],
        notes = row[ExpenseEntriesTable.notes],
        attachmentPathsJson = row[ExpenseEntriesTable.attachmentPathsJson],
        department = row[ExpenseEntriesTable.department],
        staffId = row[ExpenseEntriesTable.staffId],
        createdAt = row[ExpenseEntriesTable.createdAt],
        updatedAt = row[ExpenseEntriesTable.updatedAt],
    )
}
