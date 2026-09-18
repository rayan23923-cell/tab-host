package com.clinicsystem.queue

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class QueueWindowService(
    private val windows: QueueWindowRepository,
    private val entries: QueueEntryRepository,
) {

    suspend fun createWindow(clinicId: String, name: String, sortOrder: Int): QueueWindow {
        if (name.isBlank()) throw AppException.Validation(code = "INVALID_WINDOW_NAME", message = "Window name must not be blank")
        val now = Instant.now().toString()
        val window = QueueWindow(
            id = Ids.newId(),
            clinicId = clinicId,
            name = name,
            sortOrder = sortOrder,
            status = "waiting",
            statusNote = null,
            currentEntryId = null,
            createdAt = now,
            updatedAt = now,
        )
        windows.insert(window)
        return window
    }

    suspend fun getWindow(id: String): QueueWindow = windows.findById(id)
        ?: throw AppException.NotFound(code = "QUEUE_WINDOW_NOT_FOUND", message = "Queue window not found")

    suspend fun listWindows(clinicId: String): List<QueueWindow> = windows.listForClinic(clinicId)

    suspend fun updateWindow(id: String, name: String, sortOrder: Int): QueueWindow {
        if (name.isBlank()) throw AppException.Validation(code = "INVALID_WINDOW_NAME", message = "Window name must not be blank")
        val existing = getWindow(id)
        val updated = existing.copy(name = name, sortOrder = sortOrder, updatedAt = Instant.now().toString())
        windows.update(updated)
        return updated
    }

    suspend fun updateStatus(id: String, status: String, statusNote: String?): QueueWindow {
        if (status !in QueueWindow.VALID_STATUSES) {
            throw AppException.Validation(
                code = "INVALID_WINDOW_STATUS",
                message = "Status must be one of ${QueueWindow.VALID_STATUSES}",
            )
        }
        val existing = getWindow(id)
        val updated = existing.copy(status = status, statusNote = statusNote, updatedAt = Instant.now().toString())
        windows.update(updated)
        return updated
    }

    /** The "Call Next" action clinic staff take at a window: marks [entryId] called, assigns it
     * to this window (it may have come from the unassigned pool), and records it as the ticket
     * currently being served here, in one operation. */
    suspend fun callEntry(id: String, entryId: String): QueueWindow {
        val existing = getWindow(id)
        val entry = entries.findById(entryId)
            ?: throw AppException.NotFound(code = "QUEUE_ENTRY_NOT_FOUND", message = "Queue entry not found")
        if (entry.clinicId != existing.clinicId) {
            throw AppException.Validation(code = "QUEUE_ENTRY_WRONG_CLINIC", message = "Queue entry does not belong to this clinic")
        }

        entries.update(entry.copy(isCalled = true, windowId = id, updatedAt = Instant.now().toString()))
        val updated = existing.copy(currentEntryId = entry.id, status = "serving", updatedAt = Instant.now().toString())
        windows.update(updated)
        return updated
    }

    /** Unassigns every entry pointing at this window before deleting it, so no [QueueEntry] is
     * left referencing a window id that no longer exists. */
    suspend fun deleteWindow(id: String) {
        val existing = getWindow(id)
        for (entry in entries.listForClinic(existing.clinicId)) {
            if (entry.windowId == id) entries.update(entry.copy(windowId = null, updatedAt = Instant.now().toString()))
        }
        windows.delete(id)
    }
}
