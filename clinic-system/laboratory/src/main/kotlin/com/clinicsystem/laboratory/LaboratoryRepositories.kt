package com.clinicsystem.laboratory

interface LabTestRepository {
    suspend fun insert(test: LabTest)
    suspend fun findById(id: String): LabTest?
    suspend fun listForClinic(clinicId: String): List<LabTest>
    suspend fun update(test: LabTest)
    suspend fun delete(id: String)
}

interface LabGroupRepository {
    suspend fun insert(group: LabGroup)
    suspend fun findById(id: String): LabGroup?
    suspend fun listForClinic(clinicId: String): List<LabGroup>
    suspend fun update(group: LabGroup)
    suspend fun delete(id: String)
}

interface LabRequestRepository {
    suspend fun insert(request: LabRequest)
    suspend fun findById(id: String): LabRequest?
    suspend fun listForClinic(clinicId: String): List<LabRequest>
    suspend fun update(request: LabRequest)
    suspend fun delete(id: String)
}
