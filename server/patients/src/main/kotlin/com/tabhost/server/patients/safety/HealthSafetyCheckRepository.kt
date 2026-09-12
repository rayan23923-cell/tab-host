package com.tabhost.server.patients.safety

interface HealthSafetyCheckRepository {
    suspend fun insert(check: HealthSafetyCheck)
    suspend fun listForPatient(patientId: String): List<HealthSafetyCheck>
}
