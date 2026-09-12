package com.clinicsystem.pharmacy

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

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedPharmacyDrugRepository(private val database: Database) : PharmacyDrugRepository {
    override suspend fun insert(drug: PharmacyDrug) {
        query(database) {
            PharmacyDrugsTable.insert {
                it[id] = drug.id
                it[clinicId] = drug.clinicId
                it[name] = drug.name
                it[category] = drug.category
                it[formCategory] = drug.formCategory
                it[batchNumber] = drug.batchNumber
                it[expirationDate] = drug.expirationDate
                it[quantity] = drug.quantity
                it[purchasePrice] = drug.purchasePrice
                it[sellingPrice] = drug.sellingPrice
                it[barcode] = drug.barcode
                it[manufacturer] = drug.manufacturer
                it[box] = drug.box
                it[boxPosition] = drug.boxPosition
                it[lowStockThreshold] = drug.lowStockThreshold
                it[imagePath] = drug.imagePath
                it[supplierId] = drug.supplierId
                it[code] = drug.code
                it[strength] = drug.strength
                it[usageAr] = drug.usageAr
            }
        }
    }

    override suspend fun findById(id: String): PharmacyDrug? = query(database) {
        PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.id eq id }.map(::toDrug).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacyDrug> = query(database) {
        PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.clinicId eq clinicId }.map(::toDrug)
    }

    override suspend fun update(drug: PharmacyDrug) {
        query(database) {
            PharmacyDrugsTable.update({ PharmacyDrugsTable.id eq drug.id }) {
                it[name] = drug.name
                it[category] = drug.category
                it[formCategory] = drug.formCategory
                it[batchNumber] = drug.batchNumber
                it[expirationDate] = drug.expirationDate
                it[quantity] = drug.quantity
                it[purchasePrice] = drug.purchasePrice
                it[sellingPrice] = drug.sellingPrice
                it[barcode] = drug.barcode
                it[manufacturer] = drug.manufacturer
                it[box] = drug.box
                it[boxPosition] = drug.boxPosition
                it[lowStockThreshold] = drug.lowStockThreshold
                it[imagePath] = drug.imagePath
                it[supplierId] = drug.supplierId
                it[code] = drug.code
                it[strength] = drug.strength
                it[usageAr] = drug.usageAr
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { PharmacyDrugsTable.deleteWhere { PharmacyDrugsTable.id eq id } }
    }

    private fun toDrug(row: ResultRow) = PharmacyDrug(
        id = row[PharmacyDrugsTable.id],
        clinicId = row[PharmacyDrugsTable.clinicId],
        name = row[PharmacyDrugsTable.name],
        category = row[PharmacyDrugsTable.category],
        formCategory = row[PharmacyDrugsTable.formCategory],
        batchNumber = row[PharmacyDrugsTable.batchNumber],
        expirationDate = row[PharmacyDrugsTable.expirationDate],
        quantity = row[PharmacyDrugsTable.quantity],
        purchasePrice = row[PharmacyDrugsTable.purchasePrice],
        sellingPrice = row[PharmacyDrugsTable.sellingPrice],
        barcode = row[PharmacyDrugsTable.barcode],
        manufacturer = row[PharmacyDrugsTable.manufacturer],
        box = row[PharmacyDrugsTable.box],
        boxPosition = row[PharmacyDrugsTable.boxPosition],
        lowStockThreshold = row[PharmacyDrugsTable.lowStockThreshold],
        imagePath = row[PharmacyDrugsTable.imagePath],
        supplierId = row[PharmacyDrugsTable.supplierId],
        code = row[PharmacyDrugsTable.code],
        strength = row[PharmacyDrugsTable.strength],
        usageAr = row[PharmacyDrugsTable.usageAr],
    )
}

class ExposedPharmacyTransactionRepository(private val database: Database) : PharmacyTransactionRepository {
    override suspend fun insert(transaction: PharmacyTransaction) {
        query(database) {
            PharmacyTransactionsTable.insert {
                it[id] = transaction.id
                it[clinicId] = transaction.clinicId
                it[type] = transaction.type
                it[itemsJson] = transaction.itemsJson
                it[totalAmount] = transaction.totalAmount
                it[date] = transaction.date
                it[customerName] = transaction.customerName
                it[handledBy] = transaction.handledBy
                it[createdAt] = transaction.createdAt
            }
        }
    }

    override suspend fun findById(id: String): PharmacyTransaction? = query(database) {
        PharmacyTransactionsTable.selectAll().where { PharmacyTransactionsTable.id eq id }.map(::toTransaction).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacyTransaction> = query(database) {
        PharmacyTransactionsTable.selectAll()
            .where { PharmacyTransactionsTable.clinicId eq clinicId }
            .orderBy(PharmacyTransactionsTable.date, SortOrder.DESC)
            .map(::toTransaction)
    }

    override suspend fun delete(id: String) {
        query(database) { PharmacyTransactionsTable.deleteWhere { PharmacyTransactionsTable.id eq id } }
    }

    private fun toTransaction(row: ResultRow) = PharmacyTransaction(
        id = row[PharmacyTransactionsTable.id],
        clinicId = row[PharmacyTransactionsTable.clinicId],
        type = row[PharmacyTransactionsTable.type],
        itemsJson = row[PharmacyTransactionsTable.itemsJson],
        totalAmount = row[PharmacyTransactionsTable.totalAmount],
        date = row[PharmacyTransactionsTable.date],
        customerName = row[PharmacyTransactionsTable.customerName],
        handledBy = row[PharmacyTransactionsTable.handledBy],
        createdAt = row[PharmacyTransactionsTable.createdAt],
    )
}
