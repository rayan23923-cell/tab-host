package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

class CosmeticSessionService(private val sessions: CosmeticSessionRepository) {
    suspend fun createSession(
        clinicId: String,
        patientId: String,
        patientName: String,
        date: String,
        priceIQD: Double,
        priceUSD: Double,
        paidIQD: Double,
        paidUSD: Double,
        doctorId: String,
        notes: String?,
        type: String,
        detailsJson: String,
        id: String? = null,
    ): CosmeticSession {
        if (id != null && sessions.findById(id) != null) {
            throw AppException.Conflict(code = "COSMETIC_SESSION_ID_TAKEN", message = "A cosmetic session with this id already exists")
        }
        val now = Instant.now().toString()
        val session = CosmeticSession(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            patientName = patientName,
            date = date,
            priceIQD = priceIQD,
            priceUSD = priceUSD,
            paidIQD = paidIQD,
            paidUSD = paidUSD,
            doctorId = doctorId,
            notes = notes,
            type = type,
            detailsJson = detailsJson,
            createdAt = now,
            updatedAt = now,
        )
        sessions.insert(session)
        return session
    }

    suspend fun getSession(id: String): CosmeticSession = sessions.findById(id)
        ?: throw AppException.NotFound(code = "COSMETIC_SESSION_NOT_FOUND", message = "Cosmetic session not found")

    suspend fun listSessions(clinicId: String): List<CosmeticSession> = sessions.listForClinic(clinicId)

    suspend fun updateSession(id: String, mutate: (CosmeticSession) -> CosmeticSession): CosmeticSession {
        val existing = getSession(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        sessions.update(updated)
        return updated
    }
}

class CosmeticPackageService(private val packages: CosmeticPackageRepository) {
    suspend fun createPackage(
        clinicId: String,
        patientId: String,
        name: String,
        type: String,
        totalSessions: Int,
        usedSessions: Int,
        totalPriceIQD: Double,
        totalPriceUSD: Double,
        purchaseDate: String,
        id: String? = null,
    ): CosmeticPackage {
        if (id != null && packages.findById(id) != null) {
            throw AppException.Conflict(code = "COSMETIC_PACKAGE_ID_TAKEN", message = "A cosmetic package with this id already exists")
        }
        val pkg = CosmeticPackage(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            name = name,
            type = type,
            totalSessions = totalSessions,
            usedSessions = usedSessions,
            totalPriceIQD = totalPriceIQD,
            totalPriceUSD = totalPriceUSD,
            purchaseDate = purchaseDate,
        )
        packages.insert(pkg)
        return pkg
    }

    suspend fun getPackage(id: String): CosmeticPackage = packages.findById(id)
        ?: throw AppException.NotFound(code = "COSMETIC_PACKAGE_NOT_FOUND", message = "Cosmetic package not found")

    suspend fun listPackages(clinicId: String): List<CosmeticPackage> = packages.listForClinic(clinicId)

    suspend fun updatePackage(id: String, mutate: (CosmeticPackage) -> CosmeticPackage): CosmeticPackage {
        val existing = getPackage(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId, patientId = existing.patientId)
        packages.update(updated)
        return updated
    }
}

class CosmeticCatalogServiceService(private val services: CosmeticCatalogServiceRepository) {
    suspend fun createService(
        clinicId: String,
        name: String,
        type: String,
        price: Double,
        cost: Double,
        doctorPercentage: Double,
        id: String? = null,
    ): CosmeticCatalogService {
        if (id != null && services.findById(id) != null) {
            throw AppException.Conflict(code = "COSMETIC_CATALOG_SERVICE_ID_TAKEN", message = "A cosmetic catalog service with this id already exists")
        }
        val service = CosmeticCatalogService(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            type = type,
            price = price,
            cost = cost,
            doctorPercentage = doctorPercentage,
        )
        services.insert(service)
        return service
    }

    suspend fun getService(id: String): CosmeticCatalogService = services.findById(id)
        ?: throw AppException.NotFound(code = "COSMETIC_CATALOG_SERVICE_NOT_FOUND", message = "Cosmetic catalog service not found")

    suspend fun listServices(clinicId: String): List<CosmeticCatalogService> = services.listForClinic(clinicId)

    suspend fun updateService(id: String, mutate: (CosmeticCatalogService) -> CosmeticCatalogService): CosmeticCatalogService {
        val existing = getService(id)
        val updated = mutate(existing).copy(id = existing.id, clinicId = existing.clinicId)
        services.update(updated)
        return updated
    }

    suspend fun deleteService(id: String) {
        getService(id)
        services.delete(id)
    }
}

class CosmeticSettingsService(private val settings: CosmeticSettingsRepository) {
    suspend fun getSettings(clinicId: String): CosmeticSettings? = settings.find(clinicId)

    suspend fun upsertSettings(clinicId: String, exchangeRate: Double, detailsJson: String): CosmeticSettings {
        val updated = CosmeticSettings(clinicId = clinicId, exchangeRate = exchangeRate, detailsJson = detailsJson)
        settings.upsert(updated)
        return updated
    }
}
