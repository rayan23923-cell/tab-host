package com.clinicsystem.identity.clinic

interface ClinicRepository {
    suspend fun insert(clinic: Clinic)
    suspend fun findById(id: String): Clinic?
    suspend fun listAll(): List<Clinic>
    suspend fun update(clinic: Clinic)
    suspend fun count(): Long
}
