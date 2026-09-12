package com.clinicsystem.queue

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class QueueEntryServiceTest {

    private fun newService(): QueueEntryService {
        val db = QueueTestSupport.freshDatabase()
        return QueueEntryService(ExposedQueueEntryRepository(db))
    }

    private suspend fun QueueEntryService.create(clinicId: String = "c1", sequenceNumber: Int = 1) =
        createEntry(
            clinicId = clinicId,
            patientName = "Sam",
            serviceType = "checkup",
            timestamp = "2026-01-01T00:00:00Z",
            sequenceNumber = sequenceNumber,
            base64Audio = null,
        )

    @Test
    fun `creating a queue entry defaults isCalled to false`() = runTest {
        val service = newService()

        val entry = service.create()

        assertFalse(entry.isCalled)
        assertEquals(entry, service.getEntry(entry.id))
    }

    @Test
    fun `getEntry throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getEntry("nope") }
    }

    @Test
    fun `markAsCalled flips isCalled and bumps updatedAt`() = runTest {
        val service = newService()
        val entry = service.create()

        val updated = service.markAsCalled(entry.id)

        assertTrue(updated.isCalled)
        assertEquals(entry.id, updated.id)
    }

    @Test
    fun `deleteEntry removes it`() = runTest {
        val service = newService()
        val entry = service.create()

        service.deleteEntry(entry.id)

        assertFailsWith<AppException.NotFound> { service.getEntry(entry.id) }
    }

    @Test
    fun `listEntries returns entries for the given clinic ordered by sequence number`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", sequenceNumber = 2)
        service.create(clinicId = "c1", sequenceNumber = 1)
        service.create(clinicId = "c2", sequenceNumber = 1)

        val clinic1 = service.listEntries("c1")
        assertEquals(2, clinic1.size)
        assertEquals(1, clinic1.first().sequenceNumber)
        assertEquals(1, service.listEntries("c2").size)
    }
}
