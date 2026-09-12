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
