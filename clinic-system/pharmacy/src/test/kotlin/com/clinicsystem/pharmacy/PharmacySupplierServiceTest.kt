package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacySupplierServiceTest {

    private fun newService(): PharmacySupplierService {
        val db = PharmacyTestSupport.freshDatabase()
        return PharmacySupplierService(ExposedPharmacySupplierRepository(db))
    }

    private suspend fun PharmacySupplierService.create(clinicId: String = "c1", name: String = "Acme Pharma") = createSupplier(
        clinicId = clinicId,
        name = name,
        contactNumber = "0770 000 0000",
        email = "orders@acme.example",
        address = "Baghdad",
        notes = null,
    )

    @Test
    fun `creating a supplier stores its contact details`() = runTest {
        val service = newService()
        val supplier = service.create()
        assertEquals("Acme Pharma", supplier.name)
        assertEquals(supplier, service.getSupplier(supplier.id))
    }

    @Test
    fun `getSupplier throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getSupplier("nope") }
    }

    @Test
    fun `updateSupplier changes contact fields`() = runTest {
        val service = newService()
        val supplier = service.create()
        val updated = service.updateSupplier(supplier.id) { it.copy(contactNumber = "0790 111 1111") }
        assertEquals("0790 111 1111", updated.contactNumber)
    }

    @Test
    fun `deleteSupplier removes it`() = runTest {
        val service = newService()
        val supplier = service.create()
        service.deleteSupplier(supplier.id)
        assertFailsWith<AppException.NotFound> { service.getSupplier(supplier.id) }
    }

    @Test
    fun `listSuppliers only returns suppliers for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", name = "A")
        service.create(clinicId = "c2", name = "B")
        assertEquals(1, service.listSuppliers("c1").size)
    }
}
