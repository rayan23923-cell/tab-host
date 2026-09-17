package com.clinicsystem.queue

interface QueueWindowRepository {
    suspend fun insert(window: QueueWindow)
    suspend fun findById(id: String): QueueWindow?
    suspend fun listForClinic(clinicId: String): List<QueueWindow>
    suspend fun update(window: QueueWindow)
    suspend fun delete(id: String)
}
