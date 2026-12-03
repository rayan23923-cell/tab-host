package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.time.Instant
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class PharmacyAdHocSaleTest {

    private val actor = StockActor("u1", "pharmacist")

    @Test
    fun `items not in the catalog sell, return and stay out of stock`() = runTest {
        val db = PharmacyTestSupport.freshDatabase()
        val drugs = PharmacyDrugService(ExposedPharmacyDrugRepository(db))
        val stock = PharmacyStockService(db) { Instant.now() }
        val drug = drugs.createDrug(
            clinicId = "c1", name = "Panadol", category = "Analgesic", formCategory = "Tablet",
            batchNumber = "B1", expirationDate = LocalDate.now().plusYears(1).toString(), quantity = 10,
            purchasePrice = 1000.0, sellingPrice = 1500.0, barcode = null, manufacturer = null, box = null,
            boxPosition = null, lowStockThreshold = 5, supplierId = null, code = null, strength = null, usageAr = null,
        )
        stock.onDrugCreated(drug, actor)

        val sale = stock.sell(
            "c1", actor,
            listOf(
                SaleLine(drug.id, 2),
                // A full-length id, as the app makes them ("adhoc-" + a UUID): 42 characters.
                SaleLine("adhoc-0f8fad5b-d9cb-469f-a165-70867728950e", 3, unitPrice = 250.0, name = "كمامة", itemType = "supplies", unitCost = 100.0),
            ),
            paymentMethod = "cash",
        )
        assertEquals(3000.0 + 750.0, sale.transaction.totalAmount)
        assertEquals(2000.0 / 1 * 1 + 300.0, sale.transaction.costAmount, 0.001)
        assertTrue(sale.transaction.itemsJson.contains("\"adHoc\":true"))
        assertTrue(sale.transaction.itemsJson.contains("كمامة"))
        assertTrue(stock.listMovements("c1").none { isAdHocItem(it.drugId) })

        val ret = stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine("adhoc-0f8fad5b-d9cb-469f-a165-70867728950e", 2)), null)
        assertEquals(500.0, ret.transaction.totalAmount)
        assertFailsWith<AppException.Validation> {
            stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine("adhoc-0f8fad5b-d9cb-469f-a165-70867728950e", 2)), null)
        }
        assertFailsWith<AppException.NotFound> {
            stock.returnSale("c1", actor, sale.transaction.id, listOf(ReturnLine("adhoc-other", 1)), null)
        }
        assertFailsWith<AppException.Validation> {
            stock.sell("c1", actor, listOf(SaleLine("adhoc-x", 1, unitPrice = null, name = "شاش")))
        }
        assertFailsWith<AppException.Validation> {
            stock.sell("c1", actor, listOf(SaleLine("adhoc-y", 1, unitPrice = 100.0, name = " ")))
        }
    }
}
