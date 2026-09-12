package com.clinicsystem.patients

interface PatientRepository {
    suspend fun insert(patient: Patient)
    suspend fun findById(id: String): Patient?
    suspend fun listForClinic(clinicId: String, includeArchived: Boolean = false): List<Patient>
    suspend fun update(patient: Patient)
}
