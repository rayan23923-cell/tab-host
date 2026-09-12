package com.clinicsystem.conditions

interface MedicalConditionRepository {
    suspend fun insert(condition: MedicalCondition)
    suspend fun findById(id: String): MedicalCondition?
    suspend fun listForClinic(clinicId: String): List<MedicalCondition>
    suspend fun update(condition: MedicalCondition)
    suspend fun delete(id: String)
}

interface OralConditionRepository {
    suspend fun insert(condition: OralCondition)
    suspend fun findById(id: String): OralCondition?
    suspend fun listForClinic(clinicId: String): List<OralCondition>
    suspend fun update(condition: OralCondition)
    suspend fun delete(id: String)
}
