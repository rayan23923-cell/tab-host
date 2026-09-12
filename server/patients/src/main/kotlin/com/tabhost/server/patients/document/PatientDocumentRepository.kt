package com.tabhost.server.patients.document

interface PatientDocumentRepository {
    suspend fun insert(document: PatientDocument)
    suspend fun findById(id: String): PatientDocument?
    suspend fun listForPatient(patientId: String): List<PatientDocument>
}
