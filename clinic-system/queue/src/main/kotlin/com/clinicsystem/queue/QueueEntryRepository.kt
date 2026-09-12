package com.clinicsystem.queue

interface QueueEntryRepository {
    suspend fun insert(entry: QueueEntry)
    suspend fun findById(id: String): QueueEntry?
    suspend fun listForClinic(clinicId: String): List<QueueEntry>
    suspend fun update(entry: QueueEntry)
    suspend fun delete(id: String)
}
