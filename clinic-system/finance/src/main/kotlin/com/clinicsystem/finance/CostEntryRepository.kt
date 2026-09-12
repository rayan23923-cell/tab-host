package com.clinicsystem.finance

interface CostEntryRepository {
    suspend fun insert(entry: CostEntry)
    suspend fun findById(id: String): CostEntry?
    suspend fun listForClinic(clinicId: String): List<CostEntry>
    suspend fun update(entry: CostEntry)
    suspend fun delete(id: String)
}
