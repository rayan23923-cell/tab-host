package com.clinicsystem.finance

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class ExpenseEntryService(private val expenses: ExpenseEntryRepository) {

    suspend fun createExpenseEntry(
        clinicId: String,
        description: String,
        amount: Double,
        date: String,
        category: String,
        paymentMethod: String,
        notes: String,
        attachmentPathsJson: String,
        department: String?,
        staffId: String?,
        id: String? = null,
    ): ExpenseEntry {
        if (id != null && expenses.findById(id) != null) {
            throw AppException.Conflict(code = "EXPENSE_ID_TAKEN", message = "An expense with this id already exists")
        }
        val now = Instant.now().toString()
        val entry = ExpenseEntry(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            description = description,
            amount = amount,
            date = date,
            category = category,
            paymentMethod = paymentMethod,
            notes = notes,
            attachmentPathsJson = attachmentPathsJson,
            department = department,
            staffId = staffId,
            createdAt = now,
            updatedAt = now,
        )
        expenses.insert(entry)
        return entry
    }

    suspend fun getExpenseEntry(id: String): ExpenseEntry = expenses.findById(id)
        ?: throw AppException.NotFound(code = "EXPENSE_NOT_FOUND", message = "Expense not found")

    suspend fun listExpenseEntries(clinicId: String): List<ExpenseEntry> = expenses.listForClinic(clinicId)

    suspend fun updateExpenseEntry(id: String, mutate: (ExpenseEntry) -> ExpenseEntry): ExpenseEntry {
        val existing = getExpenseEntry(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        expenses.update(updated)
        return updated
    }

    suspend fun deleteExpenseEntry(id: String) {
        getExpenseEntry(id) // 404s if missing
        expenses.delete(id)
    }
}
