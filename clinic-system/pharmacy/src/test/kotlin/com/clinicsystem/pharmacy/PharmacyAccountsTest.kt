package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class PharmacyAccountsTest {

    private val actor = StockActor("u1", "pharmacist")

    private class Fixture(
        val drugs: PharmacyDrugService,
        val suppliersCrud: PharmacySupplierService,
        val stock: PharmacyStockService,
        val customers: PharmacyCustomerService,
        val suppliers: PharmacySupplierAccountService,
        val shifts: PharmacyShiftService,
        val tick: () -> Unit,
    )

    private fun fixture(): Fixture {
        val db = PharmacyTestSupport.freshDatabase()
        var now = Instant.parse("2026-12-02T08:00:00Z")
        val clock = { now }
        return Fixture(
            PharmacyDrugService(ExposedPharmacyDrugRepository(db)),
            PharmacySupplierService(ExposedPharmacySupplierRepository(db)),
            PharmacyStockService(db, clock),
            PharmacyCustomerService(db, clock),
            PharmacySupplierAccountService(db, clock),
            PharmacyShiftService(db, clock),
        ) { now = now.plusSeconds(60) }
    }

    private suspend fun Fixture.drug(): PharmacyDrug {
        val drug = drugs.createDrug(
            clinicId = "c1", name = "Panadol", category = "Analgesic", formCategory = "Tablet",
            batchNumber = "B1", expirationDate = LocalDate.now().plusYears(1).toString(), quantity = 100,
            purchasePrice = 1000.0, sellingPrice = 1500.0, barcode = null, manufacturer = null, box = null,
            boxPosition = null, lowStockThreshold = 5, supplierId = null, code = null, strength = null, usageAr = null,
        )
        stock.onDrugCreated(drug, actor)
        return drugs.getDrug(drug.id)
    }

    @Test
    fun `credit receipts less payments make up what is owed to a supplier`() = runTest {
        val f = fixture()
        val drug = f.drug()
        val acme = f.suppliersCrud.createSupplier("c1", "Acme", "0770", null, null, null)
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "B2", null, 10, 1000.0, null, null)), acme.id, "INV-1", null, paymentMethod = "credit")
        f.tick()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "B3", null, 5, 1000.0, null, null)), acme.id, "INV-2", null)
        f.tick()
        f.suppliers.addPayment("c1", actor, acme.id, 4000.0, "cash", null, id = "sp1")
        f.suppliers.addPayment("c1", actor, acme.id, 4000.0, "cash", null, id = "sp1") // retried: counted once

        val acc = f.suppliers.list("c1").single()
        assertEquals(10000.0, acc.creditPurchases)
        assertEquals(4000.0, acc.paid)
        assertEquals(6000.0, acc.balance)
        assertEquals(listOf("credit_purchase", "cash_purchase", "payment"), f.suppliers.statement("c1", acme.id).entries.map { it.type })

        assertFailsWith<AppException.Validation> {
            f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "B4", null, 1, 1000.0, null, null)), null, null, null, paymentMethod = "credit")
        }
        assertFailsWith<AppException.NotFound> { f.suppliers.statement("c2", acme.id) }
    }

    @Test
    fun `a shift expects opening cash plus cash takings and flags the difference`() = runTest {
        val f = fixture()
        val drug = f.drug()
        val acme = f.suppliersCrud.createSupplier("c1", "Acme", null, null, null, null)
        val ali = f.customers.create("c1", "Ali", null, null, null)

        f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 2)), paymentMethod = "cash") // before the shift: not counted
        f.tick()
        val shift = f.shifts.open("c1", actor, 10000.0, id = "s1")
        assertEquals("s1", f.shifts.open("c1", actor, 10000.0, id = "s1").id)
        assertFailsWith<AppException.Conflict> { f.shifts.open("c1", actor, 0.0) }
        f.tick()

        val cash = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 4)), paymentMethod = "cash") // 6000
        f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 2)), paymentMethod = "card") // 3000
        f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 2)), paymentMethod = "credit", customerId = ali.id, paidNow = 1000.0) // 3000, 1000 paid
        f.stock.returnSale("c1", actor, cash.transaction.id, listOf(ReturnLine(drug.id, 1)), null) // -1500
        f.customers.addPayment("c1", actor, ali.id, 500.0, null)
        f.suppliers.addPayment("c1", actor, acme.id, 2000.0, "cash", null)
        f.suppliers.addPayment("c1", actor, acme.id, 9999.0, "bank", null) // not from the drawer
        f.tick()

        val live = f.shifts.current("c1")!!
        assertEquals(3, live.summary.salesCount)
        assertEquals(6000.0, live.summary.cashSales)
        assertEquals(3000.0, live.summary.cardSales)
        assertEquals(3000.0, live.summary.creditSales)
        assertEquals(1500.0, live.summary.cashReturns)
        assertEquals(1500.0, live.summary.customerPayments)
        // 10000 + 6000 - 1500 + 1500 - 2000
        assertEquals(14000.0, live.summary.expectedCash)
        assertNull(live.difference)

        val closed = f.shifts.close("c1", actor, shift.id, 13750.0, "short")
        assertEquals(14000.0, closed.expectedCash)
        assertEquals(-250.0, closed.difference)
        assertNull(f.shifts.current("c1"))
        f.tick()
        f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1)), paymentMethod = "cash") // after close: not counted
        val again = f.shifts.close("c1", actor, shift.id, 0.0, null)
        assertEquals(13750.0, again.countedCash)
        assertEquals(14000.0, f.shifts.list("c1").single().summary.expectedCash)
    }
}
