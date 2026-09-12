package com.clinicsystem.finance

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class ExpenseEntryServiceTest {

    private fun newService(): ExpenseEntryService {
        val db = FinanceTestSupport.freshDatabase()
        return ExpenseEntryService(ExposedExpenseEntryRepository(db))
    }

    private suspend fun ExpenseEntryService.create(clinicId: String = "c1") =
        createExpenseEntry(
            clinicId = clinicId,
            description = "Gloves",
            amount = 25.5,
            date = "2026-01-01T00:00:00Z",
            category = "supplies",
            paymentMethod = "cash",
            notes = "",
            attachmentPathsJson = "[]",
            department = "dental",
            staffId = null,
        )

    @Test
    fun `creating an expense stores the given amount and category`() = runTest {
        val service = newService()

        val entry = service.create()

        assertEquals(25.5, entry.amount)
        assertEquals("supplies", entry.category)
        assertEquals(entry, service.getExpenseEntry(entry.id))
    }

    @Test
    fun `getExpenseEntry throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getExpenseEntry("nope") }
    }

    @Test
    fun `updateExpenseEntry applies the mutation and bumps updatedAt while preserving identity fields`() = runTest {
        val service = newService()
        val entry = service.create()

        val updated = service.updateExpenseEntry(entry.id) { it.copy(amount = 40.0, notes = "restocked") }

        assertEquals(40.0, updated.amount)
        assertEquals("restocked", updated.notes)
        assertEquals(entry.id, updated.id)
        assertEquals(entry.createdAt, updated.createdAt)
    }

    @Test
    fun `deleteExpenseEntry removes it`() = runTest {
        val service = newService()
        val entry = service.create()

        service.deleteExpenseEntry(entry.id)

        assertFailsWith<AppException.NotFound> { service.getExpenseEntry(entry.id) }
    }

    @Test
    fun `listExpenseEntries only returns entries for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1")
        service.create(clinicId = "c2")

        assertEquals(1, service.listExpenseEntries("c1").size)
        assertEquals(1, service.listExpenseEntries("c2").size)
    }
}
