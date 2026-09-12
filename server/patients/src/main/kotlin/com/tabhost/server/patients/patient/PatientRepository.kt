package com.tabhost.server.patients.patient

interface PatientRepository {
    suspend fun findById(id: String): Patient?
    suspend fun insert(patient: Patient)
    suspend fun update(patient: Patient)
    suspend fun listAll(): List<Patient>
}
