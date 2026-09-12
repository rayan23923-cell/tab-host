package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class CosmeticPackageServiceTest {

    private fun newService(): CosmeticPackageService {
        val db = CosmeticTestSupport.freshDatabase()
        return CosmeticPackageService(ExposedCosmeticPackageRepository(db))
    }

    private suspend fun CosmeticPackageService.newPackage(clinicId: String = "c1") = createPackage(
        clinicId = clinicId,
        patientId = "p1",
        name = "6 Laser Sessions",
        type = "laser",
        totalSessions = 6,
        usedSessions = 0,
        totalPriceIQD = 600000.0,
        totalPriceUSD = 420.0,
        purchaseDate = "2026-01-01",
    )

    @Test
    fun `creating a package stores it`() = runTest {
        val service = newService()
        val pkg = service.newPackage()
        assertEquals(6, pkg.totalSessions)
        assertEquals(pkg, service.getPackage(pkg.id))
    }

    @Test
    fun `getPackage throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getPackage("nope") }
    }

    @Test
    fun `updatePackage can deduct a used session`() = runTest {
        val service = newService()
        val pkg = service.newPackage()
        val updated = service.updatePackage(pkg.id) { it.copy(usedSessions = it.usedSessions + 1) }
        assertEquals(1, updated.usedSessions)
    }

    @Test
    fun `listPackages only returns packages for the given clinic`() = runTest {
        val service = newService()
        service.newPackage(clinicId = "c1")
        service.newPackage(clinicId = "c2")
        assertEquals(1, service.listPackages("c1").size)
    }
}
