package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class PharmacyDrugImageServiceTest {

    private fun newServices(): Pair<PharmacyDrugService, PharmacyDrugImageService> {
        val db = PharmacyTestSupport.freshDatabase()
        val repository = ExposedPharmacyDrugRepository(db)
        val storageRoot = Files.createTempDirectory("clinicsystem-pharmacy-drug-images-test").toFile()
        storageRoot.deleteOnExit()
        return PharmacyDrugService(repository) to PharmacyDrugImageService(repository, PharmacyDrugImageStorage(storageRoot))
    }

    private suspend fun PharmacyDrugService.create() = createDrug(
        clinicId = "c1", name = "Paracetamol", category = "Analgesic", formCategory = "Tablet",
        batchNumber = null, expirationDate = null, quantity = 100, purchasePrice = 1.0, sellingPrice = 2.0,
        barcode = null, manufacturer = null, box = null, boxPosition = null, lowStockThreshold = 10,
        supplierId = null, code = null, strength = null, usageAr = null,
    )

    @Test
    fun `uploading an image writes the bytes to disk and stores its metadata`() = runTest {
        val (drugs, images) = newServices()
        val drug = drugs.create()
        val bytes = "fake-png-bytes".toByteArray()
        val updated = images.upload(drug, "image/png", bytes)
        assertEquals("image/png", updated.imageContentType)
        assertEquals(bytes.toList(), images.readBytes(updated).readBytes().toList())
    }

    @Test
    fun `re-uploading overwrites the previous image rather than accumulating rows`() = runTest {
        val (drugs, images) = newServices()
        val drug = drugs.create()
        val first = images.upload(drug, "image/png", "first".toByteArray())
        val second = images.upload(first, "image/jpeg", "second".toByteArray())
        assertEquals("second", String(images.readBytes(second).readBytes()))
        assertEquals("image/jpeg", second.imageContentType)
    }

    @Test
    fun `readBytes throws NotFound when the drug has no image`() = runTest {
        val (drugs, images) = newServices()
        val drug = drugs.create()
        assertFailsWith<AppException.NotFound> { images.readBytes(drug) }
    }

    @Test
    fun `deleting removes both the stored path and the bytes on disk`() = runTest {
        val (drugs, images) = newServices()
        val drug = drugs.create()
        val uploaded = images.upload(drug, "image/png", byteArrayOf(1, 2, 3))
        val diskFile = images.readBytes(uploaded)
        val deleted = images.delete(uploaded)
        assertNull(deleted.imagePath)
        assertNull(deleted.imageContentType)
        assertFailsWith<AppException.NotFound> { images.readBytes(deleted) }
        kotlin.test.assertFalse(diskFile.exists())
    }
}
