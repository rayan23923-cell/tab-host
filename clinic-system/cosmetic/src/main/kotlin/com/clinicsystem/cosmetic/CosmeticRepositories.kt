package com.clinicsystem.cosmetic

interface CosmeticSessionRepository {
    suspend fun insert(session: CosmeticSession)
    suspend fun findById(id: String): CosmeticSession?
    suspend fun listForClinic(clinicId: String): List<CosmeticSession>
    suspend fun update(session: CosmeticSession)
}

interface CosmeticPackageRepository {
    suspend fun insert(pkg: CosmeticPackage)
    suspend fun findById(id: String): CosmeticPackage?
    suspend fun listForClinic(clinicId: String): List<CosmeticPackage>
    suspend fun update(pkg: CosmeticPackage)
}

interface CosmeticCatalogServiceRepository {
    suspend fun insert(service: CosmeticCatalogService)
    suspend fun findById(id: String): CosmeticCatalogService?
    suspend fun listForClinic(clinicId: String): List<CosmeticCatalogService>
    suspend fun update(service: CosmeticCatalogService)
    suspend fun delete(id: String)
}

interface CosmeticSettingsRepository {
    suspend fun find(clinicId: String): CosmeticSettings?
    suspend fun upsert(settings: CosmeticSettings)
}

interface CosmeticSessionFileRepository {
    suspend fun insert(file: CosmeticSessionFile)
    suspend fun findById(id: String): CosmeticSessionFile?
    suspend fun listForSession(sessionId: String): List<CosmeticSessionFile>
    suspend fun delete(id: String)
}
