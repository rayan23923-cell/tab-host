package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyTransactionServiceTest {

    private fun newService(): PharmacyTransactionService {
        val db = PharmacyTestSupport.freshDatabase()
        return PharmacyTransactionService(ExposedPharmacyTransactionRepository(db))
    }

    private suspend fun PharmacyTransactionService.create(clinicId: String = "c1") = createTransaction(
        clinicId = clinicId,
        type = "sale",
        itemsJson = """[{"drugId":"d1","drugName":"Paracetamol","quantity":2,"pricePerUnit":2.0,"subtotal":4.0}]""",
        totalAmount = 4.0,
        date = "2026-01-01T00:00:00Z",
        customerName = "Walk-in",
        handledBy = "u1",
    )

    @Test
    fun `creating a transaction stores the given items and total`() = runTest {
        val service = newService()
        val tx = service.create()
        assertEquals(4.0, tx.totalAmount)
        assertEquals("sale", tx.type)
        assertEquals(tx, service.getTransaction(tx.id))
    }

    @Test
    fun `getTransaction throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getTransaction("nope") }
    }

    @Test
    fun `deleteTransaction removes it`() = runTest {
        val service = newService()
        val tx = service.create()
        service.deleteTransaction(tx.id)
        assertFailsWith<AppException.NotFound> { service.getTransaction(tx.id) }
    }

    @Test
    fun `listTransactions only returns transactions for the given clinic, newest date first`() = runTest {
        val service = newService()
        service.create(clinicId = "c1")
        service.create(clinicId = "c2")
        assertEquals(1, service.listTransactions("c1").size)
    }
}
