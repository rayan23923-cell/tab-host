package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyRound6Test {

    private val actor = StockActor("u1", "pharmacist")

    private class Fixture(
        val drugs: PharmacyDrugService,
        val suppliersCrud: PharmacySupplierService,
        val stock: PharmacyStockService,
        val customers: PharmacyCustomerService,
        val suppliers: PharmacySupplierAccountService,
        val settings: PharmacySettingsService,
    )

    private fun fixture(): Fixture {
        val db = PharmacyTestSupport.freshDatabase()
        val clock = { Instant.now() }
        return Fixture(
            PharmacyDrugService(ExposedPharmacyDrugRepository(db)),
            PharmacySupplierService(ExposedPharmacySupplierRepository(db)),
            PharmacyStockService(db, clock),
            PharmacyCustomerService(db, clock),
            PharmacySupplierAccountService(db, clock),
            PharmacySettingsService(db, clock),
        )
    }

    private suspend fun Fixture.drug(qty: Int = 0, unitPrice: Double? = null): PharmacyDrug {
        val drug = drugs.createDrug(
            clinicId = "c1", name = "Panadol", category = "Analgesic", formCategory = "Tablet",
            batchNumber = "B1", expirationDate = LocalDate.now().plusYears(1).toString(), quantity = qty,
            purchasePrice = 1000.0, sellingPrice = 1500.0, barcode = null, manufacturer = null, box = null,
            boxPosition = null, lowStockThreshold = 5, supplierId = null, code = null, strength = null, usageAr = null,
        )
        stock.onDrugCreated(drug, actor)
        return drugs.getDrug(drug.id)
    }

    @Test
    fun `a count sets stock to what was counted, once`() = runTest {
        val f = fixture()
        val d = f.drug()
        f.stock.receive("c1", actor, listOf(ReceiveLine(d.id, "A", LocalDate.now().plusMonths(3).toString(), 10, 1000.0, null, null)), null, null, null)
        f.stock.receive("c1", actor, listOf(ReceiveLine(d.id, "B", LocalDate.now().plusMonths(9).toString(), 10, 1000.0, null, null)), null, null, null)
        val r = f.stock.countStock("c1", actor, "k1", listOf(CountLine(d.id, 14)), "shelf A")
        assertEquals(-6, r.single().difference)
        // Shortage came off the earliest-expiring batch.
        assertEquals(listOf("A" to 4, "B" to 10), f.stock.listBatches("c1", d.id).map { it.batchNumber to it.quantity })
        f.stock.countStock("c1", actor, "k1", listOf(CountLine(d.id, 14)), null)
        assertEquals(14, f.drugs.getDrug(d.id).quantity)
        f.stock.countStock("c1", actor, "k2", listOf(CountLine(d.id, 17)), null)
        assertEquals(17, f.drugs.getDrug(d.id).quantity)
    }

    @Test
    fun `goods returned to a supplier leave stock and come off what is owed`() = runTest {
        val f = fixture()
        val d = f.drug()
        val acme = f.suppliersCrud.createSupplier("c1", "Acme", null, null, null, null)
        f.stock.receive("c1", actor, listOf(ReceiveLine(d.id, "A", null, 10, 1000.0, null, null)), acme.id, null, null, paymentMethod = "credit")
        val batch = f.stock.listBatches("c1", d.id).single { it.batchNumber == "A" }
        f.stock.returnToSupplier("c1", actor, acme.id, listOf(SupplierReturnLine(batch.id, 3)), "near expiry", id = "r1")
        f.stock.returnToSupplier("c1", actor, acme.id, listOf(SupplierReturnLine(batch.id, 3)), "near expiry", id = "r1")
        assertEquals(7, f.stock.getBatch("c1", batch.id).quantity)
        val acc = f.suppliers.list("c1").single()
        assertEquals(7000.0, acc.balance)
        assertEquals("supplier_return", f.suppliers.statement("c1", acme.id).entries.last().type)
        assertFailsWith<AppException.Validation> { f.stock.returnToSupplier("c1", actor, acme.id, listOf(SupplierReturnLine(batch.id, 50)), null) }
    }

    @Test
    fun `reprice moves prices by a percent and rounds up`() = runTest {
        val f = fixture()
        val d = f.drug()
        val updated = f.stock.reprice("c1", listOf(d.id), 10.0, 250).single()
        assertEquals(1750.0, updated.sellingPrice) // 1650 → 1750
        assertEquals(1750.0 * 0.9, f.stock.reprice("c1", listOf(d.id), -10.0, 0).single().sellingPrice)
    }

    @Test
    fun `customers earn points on sales and spend them`() = runTest {
        val f = fixture()
        val d = f.drug(qty = 50)
        f.settings.save("c1", mapOf(PharmacySettingKeys.LOYALTY_PER_AMOUNT to "1000", PharmacySettingKeys.LOYALTY_POINT_VALUE to "50", "junk" to "x"))
        assertEquals(setOf("loyalty_per_amount", "loyalty_point_value"), f.settings.all("c1").keys)
        val ali = f.customers.create("c1", "Ali", null, null, null)
        val sale = f.stock.sell("c1", actor, listOf(SaleLine(d.id, 10)), paymentMethod = "cash", customerId = ali.id) // 15000 → 15 points
        assertEquals(15, f.customers.list("c1").single().points)
        f.stock.sell("c1", actor, listOf(SaleLine(d.id, 2)), discount = 500.0, paymentMethod = "cash", customerId = ali.id, redeemPoints = 10) // 2500 → 2 points
        assertEquals(7, f.customers.statement("c1", ali.id).points)
        assertFailsWith<AppException.Validation> {
            f.stock.sell("c1", actor, listOf(SaleLine(d.id, 1)), paymentMethod = "cash", customerId = ali.id, redeemPoints = 100)
        }
        f.stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine(d.id, 4)), null) // 6000 back → −6
        assertEquals(1, f.customers.list("c1").single().points)
    }

    @Test
    fun `doctor percentages are stored per doctor and odd keys are refused`() = runTest {
        val f = fixture()
        f.settings.save("c1", mapOf("doctor_pct_u-1" to "40", "doctor_pct_" to "5", "doctor_pct_a b" to "9"))
        assertEquals(mapOf("doctor_pct_u-1" to "40"), f.settings.all("c1"))
        f.settings.save("c1", mapOf("doctor_pct_u-1" to ""))
        assertEquals(emptyMap(), f.settings.all("c1"))
        // An id longer than the key column can hold is refused instead of failing the whole save.
        f.settings.save("c1", mapOf("doctor_pct_" + "x".repeat(60) to "10", "doctor_pct_u-2" to "30"))
        assertEquals(mapOf("doctor_pct_u-2" to "30"), f.settings.all("c1"))
    }

    @Test
    fun `the dental clinic's saved services list is kept`() = runTest {
        val f = fixture()
        val list = """[{"id":"s1","name":"حشوة","cost":5000.0,"expense":0.0}]"""
        val saved = f.settings.save("c1", mapOf("dental_services" to list))
        assertEquals(list, saved["dental_services"])
        assertEquals(list, f.settings.all("c1")["dental_services"])
    }
}
