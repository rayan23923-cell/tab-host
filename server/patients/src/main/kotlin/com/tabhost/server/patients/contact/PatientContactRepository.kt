package com.tabhost.server.patients.contact

interface PatientContactRepository {
    suspend fun findByPatientId(patientId: String): PatientContact?
    suspend fun upsert(contact: PatientContact)
}
