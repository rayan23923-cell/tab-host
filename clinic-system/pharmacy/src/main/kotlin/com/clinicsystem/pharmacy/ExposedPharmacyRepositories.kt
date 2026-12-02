package com.clinicsystem.pharmacy

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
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
                it[imageContentType] = drug.imageContentType
                it[supplierId] = drug.supplierId
                it[code] = drug.code
                it[strength] = drug.strength
                it[usageAr] = drug.usageAr
                it[genericName] = drug.genericName
                it[unitsPerPack] = drug.unitsPerPack
                it[unitName] = drug.unitName
                it[unitPrice] = drug.unitPrice
            }
        }
    }

    override suspend fun findById(id: String): PharmacyDrug? = query(database) {
        PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.id eq id }.map(::rowToDrug).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacyDrug> = query(database) {
        PharmacyDrugsTable.selectAll().where { PharmacyDrugsTable.clinicId eq clinicId }.map(::rowToDrug)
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
                it[imageContentType] = drug.imageContentType
                it[supplierId] = drug.supplierId
                it[code] = drug.code
                it[strength] = drug.strength
                it[usageAr] = drug.usageAr
                it[genericName] = drug.genericName
                it[unitsPerPack] = drug.unitsPerPack
                it[unitName] = drug.unitName
                it[unitPrice] = drug.unitPrice
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { PharmacyDrugsTable.deleteWhere { PharmacyDrugsTable.id eq id } }
    }

    companion object {
        fun rowToDrug(row: ResultRow) = PharmacyDrug(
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
        imageContentType = row[PharmacyDrugsTable.imageContentType],
        supplierId = row[PharmacyDrugsTable.supplierId],
        code = row[PharmacyDrugsTable.code],
        strength = row[PharmacyDrugsTable.strength],
        usageAr = row[PharmacyDrugsTable.usageAr],
        genericName = row[PharmacyDrugsTable.genericName],
        unitsPerPack = row[PharmacyDrugsTable.unitsPerPack],
        unitName = row[PharmacyDrugsTable.unitName],
        unitPrice = row[PharmacyDrugsTable.unitPrice],
    )
    }
}

class ExposedPharmacyTransactionRepository(private val database: Database) : PharmacyTransactionRepository {
    override suspend fun insert(transaction: PharmacyTransaction) {
        query(database) { insertRow(transaction) }
    }

    override suspend fun findById(id: String): PharmacyTransaction? = query(database) {
        PharmacyTransactionsTable.selectAll().where { PharmacyTransactionsTable.id eq id }.map(::rowToTransaction).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacyTransaction> = query(database) {
        PharmacyTransactionsTable.selectAll()
            .where { PharmacyTransactionsTable.clinicId eq clinicId }
            .orderBy(PharmacyTransactionsTable.date, SortOrder.DESC)
            .map(::rowToTransaction)
    }

    override suspend fun delete(id: String) {
        query(database) { PharmacyTransactionsTable.deleteWhere { PharmacyTransactionsTable.id eq id } }
    }

    companion object {
        /** Must run inside a transaction. */
        fun insertRow(transaction: PharmacyTransaction) {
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
                it[discount] = transaction.discount
                it[costAmount] = transaction.costAmount
                it[paymentMethod] = transaction.paymentMethod
                it[patientId] = transaction.patientId
                it[prescriptionId] = transaction.prescriptionId
                it[referenceId] = transaction.referenceId
                it[supplierId] = transaction.supplierId
                it[invoiceNumber] = transaction.invoiceNumber
                it[customerId] = transaction.customerId
            }
        }

        fun rowToTransaction(row: ResultRow) = PharmacyTransaction(
            id = row[PharmacyTransactionsTable.id],
            clinicId = row[PharmacyTransactionsTable.clinicId],
            type = row[PharmacyTransactionsTable.type],
            itemsJson = row[PharmacyTransactionsTable.itemsJson],
            totalAmount = row[PharmacyTransactionsTable.totalAmount],
            date = row[PharmacyTransactionsTable.date],
            customerName = row[PharmacyTransactionsTable.customerName],
            handledBy = row[PharmacyTransactionsTable.handledBy],
            createdAt = row[PharmacyTransactionsTable.createdAt],
            discount = row[PharmacyTransactionsTable.discount],
            costAmount = row[PharmacyTransactionsTable.costAmount],
            paymentMethod = row[PharmacyTransactionsTable.paymentMethod],
            patientId = row[PharmacyTransactionsTable.patientId],
            prescriptionId = row[PharmacyTransactionsTable.prescriptionId],
            referenceId = row[PharmacyTransactionsTable.referenceId],
            supplierId = row[PharmacyTransactionsTable.supplierId],
            invoiceNumber = row[PharmacyTransactionsTable.invoiceNumber],
            customerId = row[PharmacyTransactionsTable.customerId],
        )
    }
}

class ExposedPharmacySupplierRepository(private val database: Database) : PharmacySupplierRepository {
    override suspend fun insert(supplier: PharmacySupplier) {
        query(database) {
            PharmacySuppliersTable.insert {
                it[id] = supplier.id
                it[clinicId] = supplier.clinicId
                it[name] = supplier.name
                it[contactNumber] = supplier.contactNumber
                it[email] = supplier.email
                it[address] = supplier.address
                it[notes] = supplier.notes
            }
        }
    }

    override suspend fun findById(id: String): PharmacySupplier? = query(database) {
        PharmacySuppliersTable.selectAll().where { PharmacySuppliersTable.id eq id }.map(::toSupplier).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacySupplier> = query(database) {
        PharmacySuppliersTable.selectAll().where { PharmacySuppliersTable.clinicId eq clinicId }.map(::toSupplier)
    }

    override suspend fun update(supplier: PharmacySupplier) {
        query(database) {
            PharmacySuppliersTable.update({ PharmacySuppliersTable.id eq supplier.id }) {
                it[name] = supplier.name
                it[contactNumber] = supplier.contactNumber
                it[email] = supplier.email
                it[address] = supplier.address
                it[notes] = supplier.notes
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { PharmacySuppliersTable.deleteWhere { PharmacySuppliersTable.id eq id } }
    }

    private fun toSupplier(row: ResultRow) = PharmacySupplier(
        id = row[PharmacySuppliersTable.id],
        clinicId = row[PharmacySuppliersTable.clinicId],
        name = row[PharmacySuppliersTable.name],
        contactNumber = row[PharmacySuppliersTable.contactNumber],
        email = row[PharmacySuppliersTable.email],
        address = row[PharmacySuppliersTable.address],
        notes = row[PharmacySuppliersTable.notes],
    )
}

class ExposedPharmacyCategoryRepository(private val database: Database) : PharmacyCategoryRepository {
    override suspend fun insert(category: PharmacyCategory) {
        query(database) {
            PharmacyCategoriesTable.insert {
                it[clinicId] = category.clinicId
                it[type] = category.type
                it[name] = category.name
            }
        }
    }

    override suspend fun findByName(clinicId: String, type: String, name: String): PharmacyCategory? = query(database) {
        PharmacyCategoriesTable.selectAll().where {
            (PharmacyCategoriesTable.clinicId eq clinicId) and (PharmacyCategoriesTable.type eq type) and (PharmacyCategoriesTable.name eq name)
        }.map(::toCategory).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String, type: String): List<PharmacyCategory> = query(database) {
        PharmacyCategoriesTable.selectAll().where {
            (PharmacyCategoriesTable.clinicId eq clinicId) and (PharmacyCategoriesTable.type eq type)
        }.map(::toCategory)
    }

    override suspend fun rename(clinicId: String, type: String, oldName: String, newName: String) {
        query(database) {
            PharmacyCategoriesTable.update({
                (PharmacyCategoriesTable.clinicId eq clinicId) and (PharmacyCategoriesTable.type eq type) and (PharmacyCategoriesTable.name eq oldName)
            }) {
                it[name] = newName
            }
        }
    }

    override suspend fun delete(clinicId: String, type: String, name: String) {
        query(database) {
            PharmacyCategoriesTable.deleteWhere {
                (PharmacyCategoriesTable.clinicId eq clinicId) and (PharmacyCategoriesTable.type eq type) and (PharmacyCategoriesTable.name eq name)
            }
        }
    }

    private fun toCategory(row: ResultRow) = PharmacyCategory(
        clinicId = row[PharmacyCategoriesTable.clinicId],
        type = row[PharmacyCategoriesTable.type],
        name = row[PharmacyCategoriesTable.name],
    )
}

class ExposedPharmacyBoxRepository(private val database: Database) : PharmacyBoxRepository {
    override suspend fun insert(box: PharmacyBox) {
        query(database) {
            PharmacyBoxesTable.insert {
                it[clinicId] = box.clinicId
                it[name] = box.name
            }
        }
    }

    override suspend fun findByName(clinicId: String, name: String): PharmacyBox? = query(database) {
        PharmacyBoxesTable.selectAll().where {
            (PharmacyBoxesTable.clinicId eq clinicId) and (PharmacyBoxesTable.name eq name)
        }.map(::toBox).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<PharmacyBox> = query(database) {
        PharmacyBoxesTable.selectAll().where { PharmacyBoxesTable.clinicId eq clinicId }.map(::toBox)
    }

    override suspend fun rename(clinicId: String, oldName: String, newName: String) {
        query(database) {
            PharmacyBoxesTable.update({
                (PharmacyBoxesTable.clinicId eq clinicId) and (PharmacyBoxesTable.name eq oldName)
            }) {
                it[name] = newName
            }
        }
    }

    override suspend fun delete(clinicId: String, name: String) {
        query(database) {
            PharmacyBoxesTable.deleteWhere { (PharmacyBoxesTable.clinicId eq clinicId) and (PharmacyBoxesTable.name eq name) }
        }
    }

    private fun toBox(row: ResultRow) = PharmacyBox(
        clinicId = row[PharmacyBoxesTable.clinicId],
        name = row[PharmacyBoxesTable.name],
    )
}
