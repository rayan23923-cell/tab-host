package com.clinicsystem.conditions

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids

class MedicalConditionService(private val conditions: MedicalConditionRepository) {
    suspend fun createCondition(
        clinicId: String,
        name: String,
        category: String,
        imagePath: String?,
        isLocked: Boolean,
        id: String? = null,
    ): MedicalCondition {
        if (id != null && conditions.findById(id) != null) {
            throw AppException.Conflict(code = "MEDICAL_CONDITION_ID_TAKEN", message = "A medical condition with this id already exists")
        }
        val condition = MedicalCondition(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            category = category,
            imagePath = imagePath,
            isLocked = isLocked,
        )
        conditions.insert(condition)
        return condition
    }

    suspend fun getCondition(id: String): MedicalCondition = conditions.findById(id)
        ?: throw AppException.NotFound(code = "MEDICAL_CONDITION_NOT_FOUND", message = "Medical condition not found")

    suspend fun listConditions(clinicId: String): List<MedicalCondition> = conditions.listForClinic(clinicId)

    suspend fun updateCondition(id: String, mutate: (MedicalCondition) -> MedicalCondition): MedicalCondition {
        val existing = getCondition(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        conditions.update(updated)
        return updated
    }

    suspend fun deleteCondition(id: String) {
        getCondition(id)
        conditions.delete(id)
    }
}

class OralConditionService(private val conditions: OralConditionRepository) {
    suspend fun createCondition(
        clinicId: String,
        name: String,
        category: String,
        imagePath: String?,
        isLocked: Boolean,
        id: String? = null,
    ): OralCondition {
        if (id != null && conditions.findById(id) != null) {
            throw AppException.Conflict(code = "ORAL_CONDITION_ID_TAKEN", message = "An oral condition with this id already exists")
        }
        val condition = OralCondition(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            category = category,
            imagePath = imagePath,
            isLocked = isLocked,
        )
        conditions.insert(condition)
        return condition
    }

    suspend fun getCondition(id: String): OralCondition = conditions.findById(id)
        ?: throw AppException.NotFound(code = "ORAL_CONDITION_NOT_FOUND", message = "Oral condition not found")

    suspend fun listConditions(clinicId: String): List<OralCondition> = conditions.listForClinic(clinicId)

    suspend fun updateCondition(id: String, mutate: (OralCondition) -> OralCondition): OralCondition {
        val existing = getCondition(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        conditions.update(updated)
        return updated
    }

    suspend fun deleteCondition(id: String) {
        getCondition(id)
        conditions.delete(id)
    }
}
