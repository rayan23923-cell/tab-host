package com.clinicsystem.queue

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class QueueEntryService(private val entries: QueueEntryRepository) {

    suspend fun createEntry(
        clinicId: String,
        patientName: String,
        serviceType: String,
        timestamp: String,
        sequenceNumber: Int,
        base64Audio: String?,
        id: String? = null,
        windowId: String? = null,
    ): QueueEntry {
        if (id != null && entries.findById(id) != null) {
            throw AppException.Conflict(code = "QUEUE_ENTRY_ID_TAKEN", message = "A queue entry with this id already exists")
        }
        val now = Instant.now().toString()
        val entry = QueueEntry(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientName = patientName,
            serviceType = serviceType,
            timestamp = timestamp,
            sequenceNumber = sequenceNumber,
            isCalled = false,
            windowId = windowId,
            base64Audio = base64Audio,
            createdAt = now,
            updatedAt = now,
        )
        entries.insert(entry)
        return entry
    }

    suspend fun getEntry(id: String): QueueEntry = entries.findById(id)
        ?: throw AppException.NotFound(code = "QUEUE_ENTRY_NOT_FOUND", message = "Queue entry not found")

    suspend fun listEntries(clinicId: String): List<QueueEntry> = entries.listForClinic(clinicId)

    suspend fun markAsCalled(id: String): QueueEntry {
        val existing = getEntry(id)
        val updated = existing.copy(isCalled = true, updatedAt = Instant.now().toString())
        entries.update(updated)
        return updated
    }

    suspend fun assignWindow(id: String, windowId: String?): QueueEntry {
        val existing = getEntry(id)
        val updated = existing.copy(windowId = windowId, updatedAt = Instant.now().toString())
        entries.update(updated)
        return updated
    }

    suspend fun deleteEntry(id: String) {
        getEntry(id) // 404s if missing
        entries.delete(id)
    }
}
