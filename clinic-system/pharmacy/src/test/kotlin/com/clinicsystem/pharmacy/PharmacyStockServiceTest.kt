package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class PharmacyStockServiceTest {

    private val actor = StockActor("u1", "pharmacist")
    private val today: LocalDate = LocalDate.now()

    private class Fixture(val drugs: PharmacyDrugService, val stock: PharmacyStockService)

    private fun fixture(): Fixture {
        val db = PharmacyTestSupport.freshDatabase()
        return Fixture(PharmacyDrugService(ExposedPharmacyDrugRepository(db)), PharmacyStockService(db) { Instant.now() })
    }

    private suspend fun Fixture.drug(
        quantity: Int = 0,
        unitsPerPack: Int = 1,
        sellingPrice: Double = 10.0,
        barcode: String? = null,
        expiry: String? = null,
        clinicId: String = "c1",
    ): PharmacyDrug {
        val drug = drugs.createDrug(
            clinicId = clinicId, name = "Amoxicillin", category = "Antibiotic", formCategory = "Capsule",
            batchNumber = if (quantity > 0) "OLD" else null, expirationDate = expiry, quantity = quantity,
            purchasePrice = 4.0, sellingPrice = sellingPrice, barcode = barcode, manufacturer = null, box = null,
            boxPosition = null, lowStockThreshold = 5, supplierId = null, code = null, strength = null, usageAr = null,
            unitsPerPack = unitsPerPack,
        )
        stock.onDrugCreated(drug, actor)
        return drugs.getDrug(drug.id)
    }

    @Test
    fun `a new drug's starting quantity becomes an opening batch`() = runTest {
        val f = fixture()
        val drug = f.drug(quantity = 20, expiry = "2030-01-15T00:00:00.000")
        val batches = f.stock.listBatches("c1", drug.id)
        assertEquals(1, batches.size)
        assertEquals(20, batches[0].quantity)
        assertEquals("2030-01-15", batches[0].expiryDate)
        assertEquals("OLD", batches[0].batchNumber)
        assertEquals(StockMovementTypes.OPENING, f.stock.listMovements("c1", drug.id).single().type)
    }

    @Test
    fun `receiving creates separate batches per expiry and updates the drug summary`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive(
            "c1", actor,
            listOf(
                ReceiveLine(drug.id, "B2", today.plusDays(300).toString(), 10, 5.0, sellingPrice = 12.0),
                ReceiveLine(drug.id, "B1", today.plusDays(100).toString(), 5, 4.5),
            ),
            supplierId = "s1", invoiceNumber = "INV-7", date = null,
        )
        val batches = f.stock.listBatches("c1", drug.id)
        assertEquals(listOf("B1", "B2"), batches.map { it.batchNumber })
        val updated = f.drugs.getDrug(drug.id)
        assertEquals(15, updated.quantity)
        assertEquals("B1", updated.batchNumber)
        assertEquals(today.plusDays(100).toString(), updated.expirationDate)
        assertEquals(12.0, updated.sellingPrice)
        assertEquals("INV-7", batches[0].invoiceNumber)
    }

    @Test
    fun `receiving the same batch again adds to it`() = runTest {
        val f = fixture()
        val drug = f.drug()
        val exp = today.plusDays(200).toString()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "B1", exp, 10, 5.0)), null, null, null)
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "B1", exp, 7, 5.0)), null, null, null)
        assertEquals(17, f.stock.listBatches("c1", drug.id).single().quantity)
    }

    @Test
    fun `a sale takes from the batch that expires first and skips expired stock`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive(
            "c1", actor,
            listOf(
                ReceiveLine(drug.id, "LATE", today.plusDays(400).toString(), 10, 4.0),
                ReceiveLine(drug.id, "SOON", today.plusDays(30).toString(), 3, 6.0),
                ReceiveLine(drug.id, "EXPIRED", today.minusDays(1).toString(), 50, 4.0),
            ),
            null, null, null,
        )
        val result = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 5)))
        assertEquals(listOf("SOON" to 3, "LATE" to 2), result.allocations.map { it.batchNumber to it.quantity })
        assertEquals(50.0, result.transaction.totalAmount)
        assertEquals(3 * 6.0 + 2 * 4.0, result.transaction.costAmount)
        val left = f.stock.listBatches("c1", drug.id).associate { it.batchNumber!! to it.quantity }
        assertEquals(mapOf("LATE" to 8, "EXPIRED" to 50), left)
    }

    @Test
    fun `selling more than the unexpired stock is refused and changes nothing`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "A", today.plusDays(60).toString(), 4, 4.0)), null, null, null)
        val error = assertFailsWith<AppException.Conflict> { f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 5))) }
        assertEquals("PHARMACY_INSUFFICIENT_STOCK", error.code)
        assertEquals(4, f.drugs.getDrug(drug.id).quantity)
    }

    @Test
    fun `an offline sale synced later records the shortfall`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "A", today.plusDays(60).toString(), 2, 4.0)), null, null, null)
        val result = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 5)), allowShortfall = true)
        assertEquals(mapOf(drug.id to 3), result.shortfalls)
        assertEquals(0, f.drugs.getDrug(drug.id).quantity)
    }

    @Test
    fun `sending the same sale twice only sells once`() = runTest {
        val f = fixture()
        val drug = f.drug(quantity = 10)
        f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 2)), id = "sale-1")
        val again = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 2)), id = "sale-1")
        assertTrue(again.duplicate)
        assertEquals(8, f.drugs.getDrug(drug.id).quantity)
    }

    @Test
    fun `units per pack sell strips at the unit price`() = runTest {
        val f = fixture()
        val drug = f.drug(unitsPerPack = 3, sellingPrice = 9.0)
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "A", today.plusDays(90).toString(), 6, 6.0)), null, null, null)
        val result = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 4)))
        assertEquals(12.0, result.transaction.totalAmount)
        assertEquals(8.0, result.transaction.costAmount)
        assertEquals(2, f.drugs.getDrug(drug.id).quantity)
    }

    @Test
    fun `a discount lowers the total and a return refunds proportionally into the same batch`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "A", today.plusDays(90).toString(), 10, 4.0)), null, null, null)
        val sale = f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 4)), discount = 8.0)
        assertEquals(32.0, sale.transaction.totalAmount)
        val ret = f.stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine(drug.id, 2)), "wrong item")
        assertEquals(16.0, ret.transaction.totalAmount)
        assertEquals(8, f.stock.listBatches("c1", drug.id).single().quantity)
        val tooMany = assertFailsWith<AppException.Validation> {
            f.stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine(drug.id, 3)), null)
        }
        assertEquals("PHARMACY_RETURN_TOO_MANY", tooMany.code)
        val summary = f.stock.salesSummary("c1", null, null)
        assertEquals(16.0, summary.netSales)
        assertEquals(8.0, summary.costTotal)
    }

    @Test
    fun `disposing an expired batch needs a reason and is recorded`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive("c1", actor, listOf(ReceiveLine(drug.id, "X", today.minusDays(3).toString(), 5, 4.0)), null, null, null)
        val batch = f.stock.listBatches("c1", drug.id).single()
        assertFailsWith<AppException.Validation> { f.stock.adjustBatch("c1", actor, batch.id, "dispose", 0, " ") }
        f.stock.adjustBatch("c1", actor, batch.id, "dispose", 0, "Expired")
        assertEquals(0, f.drugs.getDrug(drug.id).quantity)
        val movement = f.stock.listMovements("c1", drug.id).first()
        assertEquals(StockMovementTypes.DISPOSE, movement.type)
        assertEquals(-5, movement.quantityDelta)
        assertEquals(20.0, f.stock.salesSummary("c1", null, null).disposedCost)
    }

    @Test
    fun `editing the quantity the old way becomes a recorded adjustment`() = runTest {
        val f = fixture()
        val drug = f.drug(quantity = 10)
        val lowered = f.drugs.updateDrug(drug.id) { it.copy(quantity = 7) }
        f.stock.onDrugEdited(drug, lowered, actor)
        assertEquals(7, f.stock.listBatches("c1", drug.id).sumOf { it.quantity })
        val raised = f.drugs.updateDrug(drug.id) { it.copy(quantity = 12) }
        f.stock.onDrugEdited(f.drugs.getDrug(drug.id).copy(quantity = 7), raised, actor)
        assertEquals(12, f.drugs.getDrug(drug.id).quantity)
        assertEquals(listOf(5, -3), f.stock.listMovements("c1", drug.id).filter { it.type == "adjust" }.map { it.quantityDelta }.sortedDescending())
    }

    @Test
    fun `changing the pack size keeps the number of packs`() = runTest {
        val f = fixture()
        val drug = f.drug(quantity = 4)
        val updated = f.drugs.updateDrug(drug.id) { it.copy(unitsPerPack = 10) }
        f.stock.onDrugEdited(drug, updated, actor)
        assertEquals(40, f.drugs.getDrug(drug.id).quantity)
    }

    @Test
    fun `barcodes find their drug and can't be shared between drugs`() = runTest {
        val f = fixture()
        val a = f.drug(barcode = "6251234567890")
        val b = f.drug()
        assertEquals(a.id, f.stock.findDrugByBarcode("c1", "6251234567890")?.id)
        f.stock.addBarcode("c1", a.id, "111")
        assertEquals(a.id, f.stock.findDrugByBarcode("c1", "111")?.id)
        assertFailsWith<AppException.Conflict> { f.stock.addBarcode("c1", b.id, "111") }
        assertNull(f.stock.findDrugByBarcode("c2", "111"))
    }

    @Test
    fun `expiring report lists batches within the window, nearest first`() = runTest {
        val f = fixture()
        val drug = f.drug()
        f.stock.receive(
            "c1", actor,
            listOf(
                ReceiveLine(drug.id, "FAR", today.plusDays(200).toString(), 1, 1.0),
                ReceiveLine(drug.id, "NEAR", today.plusDays(10).toString(), 1, 1.0),
                ReceiveLine(drug.id, "MID", today.plusDays(50).toString(), 1, 1.0),
            ),
            null, null, null,
        )
        assertEquals(listOf("NEAR", "MID"), f.stock.expiringBatches("c1", 60).map { it.batch.batchNumber })
    }

    @Test
    fun `dates are normalised and bad ones rejected`() {
        assertEquals("2027-05-01", PharmacyStockService.normalizeDate("2027-05-01T00:00:00.000"))
        assertEquals("2027-02-28", PharmacyStockService.normalizeDate("2027-02"))
        assertNull(PharmacyStockService.normalizeDate(" "))
        assertFailsWith<AppException.Validation> { PharmacyStockService.normalizeDate("2027-13-01") }
        assertFailsWith<AppException.Validation> { PharmacyStockService.normalizeDate("soon") }
    }

    @Test
    fun `another clinic's drug can't be sold`() = runTest {
        val f = fixture()
        val drug = f.drug(quantity = 5, clinicId = "c2")
        assertFailsWith<AppException.NotFound> { f.stock.sell("c1", actor, listOf(SaleLine(drug.id, 1))) }
    }
}
