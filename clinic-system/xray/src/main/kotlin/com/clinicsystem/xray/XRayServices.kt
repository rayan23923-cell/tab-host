package com.clinicsystem.xray

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class XRayTypeService(private val types: XRayTypeRepository) {
    suspend fun createType(
        clinicId: String,
        name: String,
        category: String,
        modality: String,
        basePrice: Double,
        reportPrice: Double,
        extraJson: String,
        id: String? = null,
    ): XRayType {
        if (id != null && types.findById(id) != null) {
            throw AppException.Conflict(code = "XRAY_TYPE_ID_TAKEN", message = "An X-ray type with this id already exists")
        }
        val type = XRayType(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            category = category,
            modality = modality,
            basePrice = basePrice,
            reportPrice = reportPrice,
            extraJson = extraJson,
        )
        types.insert(type)
        return type
    }

    suspend fun getType(id: String): XRayType = types.findById(id)
        ?: throw AppException.NotFound(code = "XRAY_TYPE_NOT_FOUND", message = "X-ray type not found")

    suspend fun listTypes(clinicId: String): List<XRayType> = types.listForClinic(clinicId)

    suspend fun updateType(id: String, mutate: (XRayType) -> XRayType): XRayType {
        val existing = getType(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        types.update(updated)
        return updated
    }

    suspend fun deleteType(id: String) {
        getType(id)
        types.delete(id)
    }
}

class XRayRequestService(private val requests: XRayRequestRepository) {
    suspend fun createRequest(
        clinicId: String,
        patientId: String,
        patientName: String,
        xrayTypeId: String,
        xrayTypeName: String,
        category: String,
        modality: String,
        side: String?,
        teethJson: String?,
        arch: String?,
        notes: String,
        date: String,
        withReport: Boolean,
        totalPrice: Double,
        basePrice: Double,
        discount: Double,
        requestedByDoctorId: String?,
        requestedByDoctorName: String?,
        id: String? = null,
    ): XRayRequest {
        if (id != null && requests.findById(id) != null) {
            throw AppException.Conflict(code = "XRAY_REQUEST_ID_TAKEN", message = "An X-ray request with this id already exists")
        }
        val now = Instant.now().toString()
        val request = XRayRequest(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            patientName = patientName,
            xrayTypeId = xrayTypeId,
            xrayTypeName = xrayTypeName,
            category = category,
            modality = modality,
            side = side,
            teethJson = teethJson,
            arch = arch,
            notes = notes,
            status = "pending",
            date = date,
            sentToAccountantDate = null,
            resultFilePathsJson = null,
            technicianNotes = null,
            withReport = withReport,
            totalPrice = totalPrice,
            basePrice = basePrice,
            discount = discount,
            requestedByDoctorId = requestedByDoctorId,
            requestedByDoctorName = requestedByDoctorName,
            isManualSend = false,
            sentToAccountant = false,
            paymentStatus = "unpaid",
            paidAmount = 0.0,
            manualSendNotes = null,
            createdAt = now,
            updatedAt = now,
        )
        requests.insert(request)
        return request
    }

    suspend fun getRequest(id: String): XRayRequest = requests.findById(id)
        ?: throw AppException.NotFound(code = "XRAY_REQUEST_NOT_FOUND", message = "X-ray request not found")

    suspend fun listRequests(clinicId: String): List<XRayRequest> = requests.listForClinic(clinicId)

    suspend fun updateRequest(id: String, mutate: (XRayRequest) -> XRayRequest): XRayRequest {
        val existing = getRequest(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            patientId = existing.patientId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        requests.update(updated)
        return updated
    }

    suspend fun deleteRequest(id: String) {
        getRequest(id)
        requests.delete(id)
    }
}
