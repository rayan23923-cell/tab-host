package com.clinicsystem.patients

interface PatientFileRepository {
    suspend fun insert(file: PatientFile)
    suspend fun findById(id: String): PatientFile?
    suspend fun listForPatient(patientId: String): List<PatientFile>
    suspend fun delete(id: String)
}
