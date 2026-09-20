package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlinx.coroutines.test.runTest

class PatientFileServiceTest {

    private fun newService(): PatientFileService {
        val db = PatientsTestSupport.freshDatabase()
        val storageRoot = Files.createTempDirectory("clinicsystem-patient-files-test").toFile()
        storageRoot.deleteOnExit()
        return PatientFileService(ExposedPatientFileRepository(db), PatientFileStorage(storageRoot))
    }

    @Test
    fun `uploading a photo writes the bytes to disk and stores its metadata`() = runTest {
        val service = newService()
        val bytes = "fake-jpeg-bytes".toByteArray()
        val file = service.uploadFile(
            clinicId = "c1",
            patientId = "p1",
            kind = "photo",
            originalFileName = "smile.jpg",
            contentType = "image/jpeg",
            bytes = bytes,
        )
        assertEquals("photo", file.kind)
        assertEquals(bytes.size.toLong(), file.sizeBytes)
        assertEquals(bytes.toList(), service.readBytes(file).readBytes().toList())
    }

    @Test
    fun `uploading an STL scan as model3d stores it and returns the same bytes`() = runTest {
        val service = newService()
        // Binary STL shape: 80-byte header, u32 count, 50 bytes per triangle. Content is irrelevant to
        // storage, but a realistic size (several MB) proves nothing truncates a large scan.
        val bytes = ByteArray(5 * 1024 * 1024) { (it % 251).toByte() }
        val file = service.uploadFile(
            clinicId = "c1",
            patientId = "p1",
            kind = "model3d",
            originalFileName = "upper_jaw.stl",
            contentType = "model/stl",
            bytes = bytes,
        )
        assertEquals("model3d", file.kind)
        assertEquals("upper_jaw.stl", file.originalFileName)
        assertEquals(bytes.size.toLong(), file.sizeBytes)
        assertEquals(bytes.toList(), service.readBytes(file).readBytes().toList())
        assertEquals(listOf(file.id), service.listFiles("p1").map { it.id })
    }

    @Test
    fun `uploading with an invalid kind is rejected`() = runTest {
        val service = newService()
        assertFailsWith<AppException.Validation> {
            service.uploadFile(
                clinicId = "c1", patientId = "p1", kind = "selfie",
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
    fun `listFiles only returns files for the given patient`() = runTest {
        val service = newService()
        service.uploadFile("c1", "p1", "photo", "a.jpg", "image/jpeg", byteArrayOf(1))
        service.uploadFile("c1", "p2", "photo", "b.jpg", "image/jpeg", byteArrayOf(2))
        assertEquals(1, service.listFiles("p1").size)
    }

    @Test
    fun `deleteFile removes both the row and the bytes on disk`() = runTest {
        val service = newService()
        val file = service.uploadFile("c1", "p1", "radiograph", "x.png", "image/png", byteArrayOf(9, 9))
        val diskFile = service.readBytes(file)
        service.deleteFile(file.id)
        assertFailsWith<AppException.NotFound> { service.getFile(file.id) }
        assertFalse(diskFile.exists())
    }
}
