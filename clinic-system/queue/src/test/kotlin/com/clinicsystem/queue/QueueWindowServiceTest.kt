package com.clinicsystem.queue

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class QueueWindowServiceTest {

    private fun newServices(): Pair<QueueWindowService, QueueEntryService> {
        val db = QueueTestSupport.freshDatabase()
        val entryRepository = ExposedQueueEntryRepository(db)
        val windowService = QueueWindowService(ExposedQueueWindowRepository(db), entryRepository)
        val entryService = QueueEntryService(entryRepository)
        return windowService to entryService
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
    fun `creating a window defaults status to waiting with no current entry`() = runTest {
        val (windows, _) = newServices()

        val window = windows.createWindow("c1", "Window 1", 0)

        assertEquals("waiting", window.status)
        assertNull(window.currentEntryId)
        assertEquals(window, windows.getWindow(window.id))
    }

    @Test
    fun `createWindow rejects a blank name`() = runTest {
        val (windows, _) = newServices()
        assertFailsWith<AppException.Validation> { windows.createWindow("c1", "  ", 0) }
    }

    @Test
    fun `getWindow throws NotFound for an unknown id`() = runTest {
        val (windows, _) = newServices()
        assertFailsWith<AppException.NotFound> { windows.getWindow("nope") }
    }

    @Test
    fun `updateWindow renames and reorders`() = runTest {
        val (windows, _) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)

        val updated = windows.updateWindow(window.id, "Window 1 renamed", 5)

        assertEquals("Window 1 renamed", updated.name)
        assertEquals(5, updated.sortOrder)
    }

    @Test
    fun `updateStatus rejects a status outside the fixed preset`() = runTest {
        val (windows, _) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)
        assertFailsWith<AppException.Validation> { windows.updateStatus(window.id, "on_lunch", null) }
    }

    @Test
    fun `updateStatus accepts a preset value and an optional note`() = runTest {
        val (windows, _) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)

        val updated = windows.updateStatus(window.id, "cleaning", "Back in 5 minutes")

        assertEquals("cleaning", updated.status)
        assertEquals("Back in 5 minutes", updated.statusNote)
    }

    @Test
    fun `callEntry marks the entry called and records it as the window's current entry`() = runTest {
        val (windows, entries) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)
        val entry = entries.create(clinicId = "c1")

        val updated = windows.callEntry(window.id, entry.id)

        assertEquals(entry.id, updated.currentEntryId)
        assertEquals("serving", updated.status)
        val calledEntry = entries.getEntry(entry.id)
        assertTrue(calledEntry.isCalled)
        assertEquals(window.id, calledEntry.windowId)
    }

    @Test
    fun `callEntry rejects an entry from a different clinic`() = runTest {
        val (windows, entries) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)
        val entry = entries.create(clinicId = "c2")

        assertFailsWith<AppException.Validation> { windows.callEntry(window.id, entry.id) }
        assertTrue(!entries.getEntry(entry.id).isCalled)
    }

    @Test
    fun `deleteWindow unassigns its entries before removing the window`() = runTest {
        val (windows, entries) = newServices()
        val window = windows.createWindow("c1", "Window 1", 0)
        val entry = entries.create(clinicId = "c1")
        entries.assignWindow(entry.id, window.id)

        windows.deleteWindow(window.id)

        assertFailsWith<AppException.NotFound> { windows.getWindow(window.id) }
        assertNull(entries.getEntry(entry.id).windowId)
    }

    @Test
    fun `listWindows returns windows for the given clinic ordered by sort order`() = runTest {
        val (windows, _) = newServices()
        windows.createWindow("c1", "Window B", 2)
        windows.createWindow("c1", "Window A", 1)
        windows.createWindow("c2", "Other clinic window", 0)

        val clinic1 = windows.listWindows("c1")
        assertEquals(2, clinic1.size)
        assertEquals("Window A", clinic1.first().name)
        assertEquals(1, windows.listWindows("c2").size)
    }
}
