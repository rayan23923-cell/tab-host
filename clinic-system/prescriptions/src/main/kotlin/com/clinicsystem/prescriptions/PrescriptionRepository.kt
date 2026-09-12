package com.clinicsystem.prescriptions

interface PrescriptionRepository {
    suspend fun insert(prescription: Prescription)
    suspend fun findById(id: String): Prescription?
    suspend fun listForClinic(clinicId: String): List<Prescription>
    suspend fun updateStatus(id: String, status: String, updatedAt: String)
    suspend fun delete(id: String)
}
