package com.clinicsystem.finance

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class CostEntryService(private val costs: CostEntryRepository) {

    suspend fun createCostEntry(
        clinicId: String,
        patientId: String,
        serviceName: String,
        totalAmount: Double,
        paidAmount: Double,
        date: String,
        department: String?,
        doctorId: String?,
        technicianId: String?,
        isDevice: Boolean,
        isMaterial: Boolean,
        id: String? = null,
    ): CostEntry {
        if (id != null && costs.findById(id) != null) {
            throw AppException.Conflict(code = "COST_ID_TAKEN", message = "A cost entry with this id already exists")
        }
        val now = Instant.now().toString()
        val entry = CostEntry(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            serviceName = serviceName,
            totalAmount = totalAmount,
            paidAmount = paidAmount,
            date = date,
            department = department,
            doctorId = doctorId,
            technicianId = technicianId,
            isDevice = isDevice,
            isMaterial = isMaterial,
            createdAt = now,
            updatedAt = now,
        )
        costs.insert(entry)
        return entry
    }

    suspend fun getCostEntry(id: String): CostEntry = costs.findById(id)
        ?: throw AppException.NotFound(code = "COST_NOT_FOUND", message = "Cost entry not found")

    suspend fun listCostEntries(clinicId: String): List<CostEntry> = costs.listForClinic(clinicId)

    suspend fun updateCostEntry(id: String, mutate: (CostEntry) -> CostEntry): CostEntry {
        val existing = getCostEntry(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        costs.update(updated)
        return updated
    }

    suspend fun deleteCostEntry(id: String) {
        getCostEntry(id) // 404s if missing
        costs.delete(id)
    }
}
