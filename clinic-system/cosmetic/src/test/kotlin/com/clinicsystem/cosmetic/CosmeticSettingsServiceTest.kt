package com.clinicsystem.cosmetic

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class CosmeticSettingsServiceTest {

    private fun newService(): CosmeticSettingsService {
        val db = CosmeticTestSupport.freshDatabase()
        return CosmeticSettingsService(ExposedCosmeticSettingsRepository(db))
    }

    @Test
    fun `getSettings returns null when nothing was ever saved`() = runTest {
        val service = newService()
        assertNull(service.getSettings("c1"))
    }

    @Test
    fun `upsertSettings inserts on first call`() = runTest {
        val service = newService()
        val settings = service.upsertSettings(clinicId = "c1", exchangeRate = 1480.0, detailsJson = """{"laserBrands":["Soprano"]}""")
        assertEquals(1480.0, settings.exchangeRate)
        assertEquals(settings, service.getSettings("c1"))
    }

    @Test
    fun `upsertSettings updates in place on a later call, one row per clinic`() = runTest {
        val service = newService()
        service.upsertSettings(clinicId = "c1", exchangeRate = 1480.0, detailsJson = "{}")
        val updated = service.upsertSettings(clinicId = "c1", exchangeRate = 1500.0, detailsJson = """{"laserBrands":["Soprano","Candela"]}""")
        assertEquals(1500.0, updated.exchangeRate)
        assertEquals(updated, service.getSettings("c1"))
    }

    @Test
    fun `settings for different clinics do not collide`() = runTest {
        val service = newService()
        service.upsertSettings(clinicId = "c1", exchangeRate = 1480.0, detailsJson = "{}")
        service.upsertSettings(clinicId = "c2", exchangeRate = 1550.0, detailsJson = "{}")
        assertEquals(1480.0, service.getSettings("c1")?.exchangeRate)
        assertEquals(1550.0, service.getSettings("c2")?.exchangeRate)
    }
}
