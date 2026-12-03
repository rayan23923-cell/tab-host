package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyCustomerServiceTest {

    private val actor = StockActor("u1", "pharmacist")

    private class Fixture(val drugs: PharmacyDrugService, val stock: PharmacyStockService, val customers: PharmacyCustomerService)

    private fun fixture(): Fixture {
        val db = PharmacyTestSupport.freshDatabase()
        return Fixture(PharmacyDrugService(ExposedPharmacyDrugRepository(db)), PharmacyStockService(db) { Instant.now() }, PharmacyCustomerService(db))
    }

    private suspend fun Fixture.drug(): PharmacyDrug {
        val drug = drugs.createDrug(
            clinicId = "c1", name = "Panadol", category = "Analgesic", formCategory = "Tablet",
            batchNumber = "B1", expirationDate = LocalDate.now().plusYears(1).toString(), quantity = 50,
            purchasePrice = 1000.0, sellingPrice = 1500.0, barcode = null, manufacturer = null, box = null,
            boxPosition = null, lowStockThreshold = 5, supplierId = null, code = null, strength = null, usageAr = null,
        )
        stock.onDrugCreated(drug, actor)
        return drugs.getDrug(drug.id)
    }

    @Test
    fun `credit sales, returns and payments make up the balance`() = runTest {
        val f = fixture()
        val drug = f.drug()
        val ali = f.customers.create("c1", "علي", "0770", null, null)
        val sale = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 4)), paymentMethod = "credit", customerId = ali.id, paidNow = 1000.0)
        assertEquals("علي", sale.transaction.customerName)
        assertEquals(6000.0, sale.transaction.totalAmount)
        assertEquals(5000.0, f.customers.statement("c1", ali.id).balance)

        f.stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine(drug.id, 1)), null)
        assertEquals(3500.0, f.customers.statement("c1", ali.id).balance)

        f.customers.addPayment("c1", actor, ali.id, 2000.0, "cash", id = "p1")
        f.customers.addPayment("c1", actor, ali.id, 2000.0, "cash", id = "p1") // retried: counted once
        val list = f.customers.list("c1")
        assertEquals(1500.0, list.single().balance)
        assertEquals(listOf("sale", "payment", "return", "payment"), f.customers.statement("c1", ali.id).entries.map { it.type })

        assertFailsWith<AppException.Conflict> { f.customers.delete("c1", ali.id) }
    }

    @Test
    fun `cash sales don't touch the balance and get sequential invoice numbers`() = runTest {
        val f = fixture()
        val drug = f.drug()
        val c = f.customers.create("c1", "Sara", null, null, null)
        val a = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1)), paymentMethod = "cash", customerId = c.id)
        val b = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1)), paymentMethod = "cash")
        assertEquals("1", a.transaction.invoiceNumber)
        assertEquals("2", b.transaction.invoiceNumber)
        assertEquals(0.0, f.customers.statement("c1", c.id).balance)
    }

    @Test
    fun `a credit sale needs a customer unless it was made offline`() = runTest {
        val f = fixture()
        val drug = f.drug()
        assertFailsWith<AppException.Validation> {
            f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1)), paymentMethod = "credit")
        }
        val offline = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1)), paymentMethod = "credit", customerId = "gone", allowShortfall = true)
        assertEquals(null, offline.transaction.customerId)
    }

    @Test
    fun `customers are kept per clinic`() = runTest {
        val f = fixture()
        val c = f.customers.create("c1", "Ali", null, null, null)
        assertFailsWith<AppException.NotFound> { f.customers.statement("c2", c.id) }
        assertEquals(0, f.customers.list("c2").size)
    }
}
