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
        supplierId: String?,
        code: String?,
        strength: String?,
        usageAr: String?,
        id: String? = null,
        genericName: String? = null,
        unitsPerPack: Int = 1,
        unitName: String? = null,
        unitPrice: Double? = null,
    ): PharmacyDrug {
        if (unitsPerPack < 1) {
            throw AppException.Validation(code = "PHARMACY_UNITS_PER_PACK_INVALID", message = "unitsPerPack must be at least 1")
        }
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
            // Never accepted from the create request — set only via PharmacyDrugImageService.
            imagePath = null,
            imageContentType = null,
            supplierId = supplierId,
            code = code,
            strength = strength,
            usageAr = usageAr,
            genericName = genericName,
            unitsPerPack = unitsPerPack,
            unitName = unitName,
            unitPrice = unitPrice,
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

class PharmacySupplierService(private val suppliers: PharmacySupplierRepository) {
    suspend fun createSupplier(
        clinicId: String,
        name: String,
        contactNumber: String?,
        email: String?,
        address: String?,
        notes: String?,
        id: String? = null,
    ): PharmacySupplier {
        if (id != null && suppliers.findById(id) != null) {
            throw AppException.Conflict(code = "PHARMACY_SUPPLIER_ID_TAKEN", message = "A pharmacy supplier with this id already exists")
        }
        val supplier = PharmacySupplier(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            contactNumber = contactNumber,
            email = email,
            address = address,
            notes = notes,
        )
        suppliers.insert(supplier)
        return supplier
    }

    suspend fun getSupplier(id: String): PharmacySupplier = suppliers.findById(id)
        ?: throw AppException.NotFound(code = "PHARMACY_SUPPLIER_NOT_FOUND", message = "Pharmacy supplier not found")

    suspend fun listSuppliers(clinicId: String): List<PharmacySupplier> = suppliers.listForClinic(clinicId)

    suspend fun updateSupplier(id: String, mutate: (PharmacySupplier) -> PharmacySupplier): PharmacySupplier {
        val existing = getSupplier(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        suppliers.update(updated)
        return updated
    }

    suspend fun deleteSupplier(id: String) {
        getSupplier(id)
        suppliers.delete(id)
    }
}

/** Backs both the client's `formCategories` and `drugCategories` lists — [type] is `"form"` or
 * `"drug"`, matching the client's own local unified `pharmacy_categories` cache table. */
class PharmacyCategoryService(private val categories: PharmacyCategoryRepository) {
    suspend fun createCategory(clinicId: String, type: String, name: String): PharmacyCategory {
        if (categories.findByName(clinicId, type, name) != null) {
            throw AppException.Conflict(code = "PHARMACY_CATEGORY_NAME_TAKEN", message = "A $type category named '$name' already exists")
        }
        val category = PharmacyCategory(clinicId = clinicId, type = type, name = name)
        categories.insert(category)
        return category
    }

    suspend fun listCategories(clinicId: String, type: String): List<PharmacyCategory> = categories.listForClinic(clinicId, type)

    suspend fun renameCategory(clinicId: String, type: String, oldName: String, newName: String): PharmacyCategory {
        if (categories.findByName(clinicId, type, oldName) == null) {
            throw AppException.NotFound(code = "PHARMACY_CATEGORY_NOT_FOUND", message = "$type category '$oldName' not found")
        }
        if (oldName != newName && categories.findByName(clinicId, type, newName) != null) {
            throw AppException.Conflict(code = "PHARMACY_CATEGORY_NAME_TAKEN", message = "A $type category named '$newName' already exists")
        }
        categories.rename(clinicId, type, oldName, newName)
        return PharmacyCategory(clinicId = clinicId, type = type, name = newName)
    }

    suspend fun deleteCategory(clinicId: String, type: String, name: String) {
        if (categories.findByName(clinicId, type, name) == null) {
            throw AppException.NotFound(code = "PHARMACY_CATEGORY_NOT_FOUND", message = "$type category '$name' not found")
        }
        categories.delete(clinicId, type, name)
    }
}

class PharmacyBoxService(private val boxes: PharmacyBoxRepository) {
    suspend fun createBox(clinicId: String, name: String): PharmacyBox {
        if (boxes.findByName(clinicId, name) != null) {
            throw AppException.Conflict(code = "PHARMACY_BOX_NAME_TAKEN", message = "A box named '$name' already exists")
        }
        val box = PharmacyBox(clinicId = clinicId, name = name)
        boxes.insert(box)
        return box
    }

    suspend fun listBoxes(clinicId: String): List<PharmacyBox> = boxes.listForClinic(clinicId)

    suspend fun renameBox(clinicId: String, oldName: String, newName: String): PharmacyBox {
        if (boxes.findByName(clinicId, oldName) == null) {
            throw AppException.NotFound(code = "PHARMACY_BOX_NOT_FOUND", message = "Box '$oldName' not found")
        }
        if (oldName != newName && boxes.findByName(clinicId, newName) != null) {
            throw AppException.Conflict(code = "PHARMACY_BOX_NAME_TAKEN", message = "A box named '$newName' already exists")
        }
        boxes.rename(clinicId, oldName, newName)
        return PharmacyBox(clinicId = clinicId, name = newName)
    }

    suspend fun deleteBox(clinicId: String, name: String) {
        if (boxes.findByName(clinicId, name) == null) {
            throw AppException.NotFound(code = "PHARMACY_BOX_NOT_FOUND", message = "Box '$name' not found")
        }
        boxes.delete(clinicId, name)
    }
}
