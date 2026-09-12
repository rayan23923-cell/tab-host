package com.clinicsystem.finance

interface ExpenseEntryRepository {
    suspend fun insert(entry: ExpenseEntry)
    suspend fun findById(id: String): ExpenseEntry?
    suspend fun listForClinic(clinicId: String): List<ExpenseEntry>
    suspend fun update(entry: ExpenseEntry)
    suspend fun delete(id: String)
}
