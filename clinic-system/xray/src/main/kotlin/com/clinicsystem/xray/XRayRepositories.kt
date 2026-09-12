package com.clinicsystem.xray

interface XRayTypeRepository {
    suspend fun insert(type: XRayType)
    suspend fun findById(id: String): XRayType?
    suspend fun listForClinic(clinicId: String): List<XRayType>
    suspend fun update(type: XRayType)
    suspend fun delete(id: String)
}

interface XRayRequestRepository {
    suspend fun insert(request: XRayRequest)
    suspend fun findById(id: String): XRayRequest?
    suspend fun listForClinic(clinicId: String): List<XRayRequest>
    suspend fun update(request: XRayRequest)
    suspend fun delete(id: String)
}
