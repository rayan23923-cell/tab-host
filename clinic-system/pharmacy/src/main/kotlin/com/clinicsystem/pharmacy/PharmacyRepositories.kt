package com.clinicsystem.pharmacy

interface PharmacyDrugRepository {
    suspend fun insert(drug: PharmacyDrug)
    suspend fun findById(id: String): PharmacyDrug?
    suspend fun listForClinic(clinicId: String): List<PharmacyDrug>
    suspend fun update(drug: PharmacyDrug)
    suspend fun delete(id: String)
}

interface PharmacyTransactionRepository {
    suspend fun insert(transaction: PharmacyTransaction)
    suspend fun findById(id: String): PharmacyTransaction?
    suspend fun listForClinic(clinicId: String): List<PharmacyTransaction>
    suspend fun delete(id: String)
}

interface PharmacySupplierRepository {
    suspend fun insert(supplier: PharmacySupplier)
    suspend fun findById(id: String): PharmacySupplier?
    suspend fun listForClinic(clinicId: String): List<PharmacySupplier>
    suspend fun update(supplier: PharmacySupplier)
    suspend fun delete(id: String)
}

interface PharmacyCategoryRepository {
    suspend fun insert(category: PharmacyCategory)
    suspend fun findByName(clinicId: String, type: String, name: String): PharmacyCategory?
    suspend fun listForClinic(clinicId: String, type: String): List<PharmacyCategory>
    suspend fun rename(clinicId: String, type: String, oldName: String, newName: String)
    suspend fun delete(clinicId: String, type: String, name: String)
}

interface PharmacyBoxRepository {
    suspend fun insert(box: PharmacyBox)
    suspend fun findByName(clinicId: String, name: String): PharmacyBox?
    suspend fun listForClinic(clinicId: String): List<PharmacyBox>
    suspend fun rename(clinicId: String, oldName: String, newName: String)
    suspend fun delete(clinicId: String, name: String)
}
