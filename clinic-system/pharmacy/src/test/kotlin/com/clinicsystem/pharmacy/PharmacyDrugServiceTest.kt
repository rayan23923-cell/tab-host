package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyDrugServiceTest {

    private fun newService(): PharmacyDrugService {
        val db = PharmacyTestSupport.freshDatabase()
        return PharmacyDrugService(ExposedPharmacyDrugRepository(db))
    }

    private suspend fun PharmacyDrugService.create(clinicId: String = "c1", name: String = "Paracetamol") = createDrug(
        clinicId = clinicId,
        name = name,
        category = "Analgesic",
        formCategory = "Tablet",
        batchNumber = null,
        expirationDate = null,
        quantity = 100,
        purchasePrice = 1.0,
        sellingPrice = 2.0,
        barcode = null,
        manufacturer = null,
        box = null,
        boxPosition = null,
        lowStockThreshold = 10,
        imagePath = null,
        supplierId = null,
        code = null,
        strength = null,
        usageAr = null,
    )

    @Test
    fun `creating a drug stores the given quantity and prices`() = runTest {
        val service = newService()
        val drug = service.create()
        assertEquals(100, drug.quantity)
        assertEquals(2.0, drug.sellingPrice)
        assertEquals(drug, service.getDrug(drug.id))
    }

    @Test
    fun `getDrug throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getDrug("nope") }
    }

    @Test
    fun `updateDrug can deduct quantity after a sale`() = runTest {
        val service = newService()
        val drug = service.create()
        val updated = service.updateDrug(drug.id) { it.copy(quantity = it.quantity - 5) }
        assertEquals(95, updated.quantity)
    }

    @Test
    fun `deleteDrug removes it`() = runTest {
        val service = newService()
        val drug = service.create()
        service.deleteDrug(drug.id)
        assertFailsWith<AppException.NotFound> { service.getDrug(drug.id) }
    }

    @Test
    fun `listDrugs only returns drugs for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", name = "A")
        service.create(clinicId = "c2", name = "B")
        assertEquals(1, service.listDrugs("c1").size)
    }
}
