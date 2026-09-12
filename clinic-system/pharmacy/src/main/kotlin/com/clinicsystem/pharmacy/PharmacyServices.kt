package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class PharmacyDrugService(private val drugs: PharmacyDrugRepository) {
    suspend fun createDrug(
        clinicId: String,
        name: String,
        category: String,
        formCategory: String,
        batchNumber: String?,
        expirationDate: String?,
        quantity: Int,
        purchasePrice: Double,
        sellingPrice: Double,
        barcode: String?,
        manufacturer: String?,
        box: String?,
        boxPosition: String?,
        lowStockThreshold: Int,
        imagePath: String?,
        supplierId: String?,
        code: String?,
        strength: String?,
        usageAr: String?,
        id: String? = null,
    ): PharmacyDrug {
        if (id != null && drugs.findById(id) != null) {
            throw AppException.Conflict(code = "PHARMACY_DRUG_ID_TAKEN", message = "A pharmacy drug with this id already exists")
        }
        val drug = PharmacyDrug(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            category = category,
            formCategory = formCategory,
            batchNumber = batchNumber,
            expirationDate = expirationDate,
            quantity = quantity,
            purchasePrice = purchasePrice,
            sellingPrice = sellingPrice,
            barcode = barcode,
            manufacturer = manufacturer,
            box = box,
            boxPosition = boxPosition,
            lowStockThreshold = lowStockThreshold,
            imagePath = imagePath,
            supplierId = supplierId,
            code = code,
            strength = strength,
            usageAr = usageAr,
        )
        drugs.insert(drug)
        return drug
    }

    suspend fun getDrug(id: String): PharmacyDrug = drugs.findById(id)
        ?: throw AppException.NotFound(code = "PHARMACY_DRUG_NOT_FOUND", message = "Pharmacy drug not found")

    suspend fun listDrugs(clinicId: String): List<PharmacyDrug> = drugs.listForClinic(clinicId)

    suspend fun updateDrug(id: String, mutate: (PharmacyDrug) -> PharmacyDrug): PharmacyDrug {
        val existing = getDrug(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        drugs.update(updated)
        return updated
    }

    suspend fun deleteDrug(id: String) {
        getDrug(id)
        drugs.delete(id)
    }
}

class PharmacyTransactionService(private val transactions: PharmacyTransactionRepository) {
    suspend fun createTransaction(
        clinicId: String,
        type: String,
        itemsJson: String,
        totalAmount: Double,
        date: String,
        customerName: String?,
        handledBy: String?,
        id: String? = null,
    ): PharmacyTransaction {
        if (id != null && transactions.findById(id) != null) {
            throw AppException.Conflict(code = "PHARMACY_TRANSACTION_ID_TAKEN", message = "A pharmacy transaction with this id already exists")
        }
        val transaction = PharmacyTransaction(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            type = type,
            itemsJson = itemsJson,
            totalAmount = totalAmount,
            date = date,
            customerName = customerName,
            handledBy = handledBy,
            createdAt = Instant.now().toString(),
        )
        transactions.insert(transaction)
        return transaction
    }

    suspend fun getTransaction(id: String): PharmacyTransaction = transactions.findById(id)
        ?: throw AppException.NotFound(code = "PHARMACY_TRANSACTION_NOT_FOUND", message = "Pharmacy transaction not found")

    suspend fun listTransactions(clinicId: String): List<PharmacyTransaction> = transactions.listForClinic(clinicId)

    suspend fun deleteTransaction(id: String) {
        getTransaction(id)
        transactions.delete(id)
    }
}
