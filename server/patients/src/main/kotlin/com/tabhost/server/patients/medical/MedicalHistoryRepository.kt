package com.tabhost.server.patients.medical

interface MedicalHistoryRepository {
    suspend fun insert(entry: MedicalHistoryEntry)
    suspend fun listForPatient(patientId: String): List<MedicalHistoryEntry>
}

interface AllergyRepository {
    suspend fun insert(entry: AllergyEntry)
    suspend fun listForPatient(patientId: String): List<AllergyEntry>
}
