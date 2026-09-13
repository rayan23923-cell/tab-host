package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlinx.coroutines.test.runTest

class CosmeticSessionFileServiceTest {

    private fun newService(): CosmeticSessionFileService {
        val db = CosmeticTestSupport.freshDatabase()
        val storageRoot = Files.createTempDirectory("clinicsystem-cosmetic-session-files-test").toFile()
        storageRoot.deleteOnExit()
        return CosmeticSessionFileService(ExposedCosmeticSessionFileRepository(db), CosmeticSessionFileStorage(storageRoot))
    }

    @Test
    fun `uploading a before photo writes the bytes to disk and stores its metadata`() = runTest {
        val service = newService()
        val bytes = "fake-jpeg-bytes".toByteArray()
        val file = service.uploadFile(
            clinicId = "c1",
            sessionId = "s1",
            kind = "before",
            originalFileName = "before.jpg",
            contentType = "image/jpeg",
            bytes = bytes,
        )
        assertEquals("before", file.kind)
        assertEquals(bytes.size.toLong(), file.sizeBytes)
        assertEquals(bytes.toList(), service.readBytes(file).readBytes().toList())
    }

    @Test
    fun `uploading with an invalid kind is rejected`() = runTest {
        val service = newService()
        assertFailsWith<AppException.Validation> {
            service.uploadFile(
                clinicId = "c1", sessionId = "s1", kind = "during",
                originalFileName = "a.jpg", contentType = "image/jpeg", bytes = byteArrayOf(1, 2, 3),
            )
        }
    }

    @Test
    fun `getFile throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getFile("nope") }
    }

    @Test
    fun `listFiles only returns files for the given session`() = runTest {
        val service = newService()
        service.uploadFile("c1", "s1", "before", "a.jpg", "image/jpeg", byteArrayOf(1))
        service.uploadFile("c1", "s2", "after", "b.jpg", "image/jpeg", byteArrayOf(2))
        assertEquals(1, service.listFiles("s1").size)
    }

    @Test
    fun `deleteFile removes both the row and the bytes on disk`() = runTest {
        val service = newService()
        val file = service.uploadFile("c1", "s1", "after", "x.png", "image/png", byteArrayOf(9, 9))
        val diskFile = service.readBytes(file)
        service.deleteFile(file.id)
        assertFailsWith<AppException.NotFound> { service.getFile(file.id) }
        assertFalse(diskFile.exists())
    }
}
