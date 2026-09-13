package com.clinicsystem.cosmetic

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedCosmeticSessionRepository(private val database: Database) : CosmeticSessionRepository {
    override suspend fun insert(session: CosmeticSession) {
        query(database) {
            CosmeticSessionsTable.insert {
                it[id] = session.id
                it[clinicId] = session.clinicId
                it[patientId] = session.patientId
                it[patientName] = session.patientName
                it[date] = session.date
                it[priceIQD] = session.priceIQD
                it[priceUSD] = session.priceUSD
                it[paidIQD] = session.paidIQD
                it[paidUSD] = session.paidUSD
                it[doctorId] = session.doctorId
                it[notes] = session.notes
                it[type] = session.type
                it[detailsJson] = session.detailsJson
                it[createdAt] = session.createdAt
                it[updatedAt] = session.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): CosmeticSession? = query(database) {
        CosmeticSessionsTable.selectAll().where { CosmeticSessionsTable.id eq id }.map(::toSession).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<CosmeticSession> = query(database) {
        CosmeticSessionsTable.selectAll().where { CosmeticSessionsTable.clinicId eq clinicId }.map(::toSession)
    }

    override suspend fun update(session: CosmeticSession) {
        query(database) {
            CosmeticSessionsTable.update({ CosmeticSessionsTable.id eq session.id }) {
                it[patientId] = session.patientId
                it[patientName] = session.patientName
                it[date] = session.date
                it[priceIQD] = session.priceIQD
                it[priceUSD] = session.priceUSD
                it[paidIQD] = session.paidIQD
                it[paidUSD] = session.paidUSD
                it[doctorId] = session.doctorId
                it[notes] = session.notes
                it[type] = session.type
                it[detailsJson] = session.detailsJson
                it[updatedAt] = session.updatedAt
            }
        }
    }

    private fun toSession(row: ResultRow) = CosmeticSession(
        id = row[CosmeticSessionsTable.id],
        clinicId = row[CosmeticSessionsTable.clinicId],
        patientId = row[CosmeticSessionsTable.patientId],
        patientName = row[CosmeticSessionsTable.patientName],
        date = row[CosmeticSessionsTable.date],
        priceIQD = row[CosmeticSessionsTable.priceIQD],
        priceUSD = row[CosmeticSessionsTable.priceUSD],
        paidIQD = row[CosmeticSessionsTable.paidIQD],
        paidUSD = row[CosmeticSessionsTable.paidUSD],
        doctorId = row[CosmeticSessionsTable.doctorId],
        notes = row[CosmeticSessionsTable.notes],
        type = row[CosmeticSessionsTable.type],
        detailsJson = row[CosmeticSessionsTable.detailsJson],
        createdAt = row[CosmeticSessionsTable.createdAt],
        updatedAt = row[CosmeticSessionsTable.updatedAt],
    )
}

class ExposedCosmeticPackageRepository(private val database: Database) : CosmeticPackageRepository {
    override suspend fun insert(pkg: CosmeticPackage) {
        query(database) {
            CosmeticPackagesTable.insert {
                it[id] = pkg.id
                it[clinicId] = pkg.clinicId
                it[patientId] = pkg.patientId
                it[name] = pkg.name
                it[type] = pkg.type
                it[totalSessions] = pkg.totalSessions
                it[usedSessions] = pkg.usedSessions
                it[totalPriceIQD] = pkg.totalPriceIQD
                it[totalPriceUSD] = pkg.totalPriceUSD
                it[purchaseDate] = pkg.purchaseDate
            }
        }
    }

    override suspend fun findById(id: String): CosmeticPackage? = query(database) {
        CosmeticPackagesTable.selectAll().where { CosmeticPackagesTable.id eq id }.map(::toPackage).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<CosmeticPackage> = query(database) {
        CosmeticPackagesTable.selectAll().where { CosmeticPackagesTable.clinicId eq clinicId }.map(::toPackage)
    }

    override suspend fun update(pkg: CosmeticPackage) {
        query(database) {
            CosmeticPackagesTable.update({ CosmeticPackagesTable.id eq pkg.id }) {
                it[name] = pkg.name
                it[type] = pkg.type
                it[totalSessions] = pkg.totalSessions
                it[usedSessions] = pkg.usedSessions
                it[totalPriceIQD] = pkg.totalPriceIQD
                it[totalPriceUSD] = pkg.totalPriceUSD
                it[purchaseDate] = pkg.purchaseDate
            }
        }
    }

    private fun toPackage(row: ResultRow) = CosmeticPackage(
        id = row[CosmeticPackagesTable.id],
        clinicId = row[CosmeticPackagesTable.clinicId],
        patientId = row[CosmeticPackagesTable.patientId],
        name = row[CosmeticPackagesTable.name],
        type = row[CosmeticPackagesTable.type],
        totalSessions = row[CosmeticPackagesTable.totalSessions],
        usedSessions = row[CosmeticPackagesTable.usedSessions],
        totalPriceIQD = row[CosmeticPackagesTable.totalPriceIQD],
        totalPriceUSD = row[CosmeticPackagesTable.totalPriceUSD],
        purchaseDate = row[CosmeticPackagesTable.purchaseDate],
    )
}

class ExposedCosmeticCatalogServiceRepository(private val database: Database) : CosmeticCatalogServiceRepository {
    override suspend fun insert(service: CosmeticCatalogService) {
        query(database) {
            CosmeticCatalogServicesTable.insert {
                it[id] = service.id
                it[clinicId] = service.clinicId
                it[name] = service.name
                it[type] = service.type
                it[price] = service.price
                it[cost] = service.cost
                it[doctorPercentage] = service.doctorPercentage
            }
        }
    }

    override suspend fun findById(id: String): CosmeticCatalogService? = query(database) {
        CosmeticCatalogServicesTable.selectAll().where { CosmeticCatalogServicesTable.id eq id }.map(::toService).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<CosmeticCatalogService> = query(database) {
        CosmeticCatalogServicesTable.selectAll().where { CosmeticCatalogServicesTable.clinicId eq clinicId }.map(::toService)
    }

    override suspend fun update(service: CosmeticCatalogService) {
        query(database) {
            CosmeticCatalogServicesTable.update({ CosmeticCatalogServicesTable.id eq service.id }) {
                it[name] = service.name
                it[type] = service.type
                it[price] = service.price
                it[cost] = service.cost
                it[doctorPercentage] = service.doctorPercentage
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { CosmeticCatalogServicesTable.deleteWhere { CosmeticCatalogServicesTable.id eq id } }
    }

    private fun toService(row: ResultRow) = CosmeticCatalogService(
        id = row[CosmeticCatalogServicesTable.id],
        clinicId = row[CosmeticCatalogServicesTable.clinicId],
        name = row[CosmeticCatalogServicesTable.name],
        type = row[CosmeticCatalogServicesTable.type],
        price = row[CosmeticCatalogServicesTable.price],
        cost = row[CosmeticCatalogServicesTable.cost],
        doctorPercentage = row[CosmeticCatalogServicesTable.doctorPercentage],
    )
}

class ExposedCosmeticSettingsRepository(private val database: Database) : CosmeticSettingsRepository {
    override suspend fun find(clinicId: String): CosmeticSettings? = query(database) {
        CosmeticSettingsTable.selectAll().where { CosmeticSettingsTable.clinicId eq clinicId }.map(::toSettings).singleOrNull()
    }

    override suspend fun upsert(settings: CosmeticSettings) {
        query(database) {
            val exists = CosmeticSettingsTable.selectAll().where { CosmeticSettingsTable.clinicId eq settings.clinicId }.any()
            if (exists) {
                CosmeticSettingsTable.update({ CosmeticSettingsTable.clinicId eq settings.clinicId }) {
                    it[exchangeRate] = settings.exchangeRate
                    it[detailsJson] = settings.detailsJson
                }
            } else {
                CosmeticSettingsTable.insert {
                    it[clinicId] = settings.clinicId
                    it[exchangeRate] = settings.exchangeRate
                    it[detailsJson] = settings.detailsJson
                }
            }
        }
    }

    private fun toSettings(row: ResultRow) = CosmeticSettings(
        clinicId = row[CosmeticSettingsTable.clinicId],
        exchangeRate = row[CosmeticSettingsTable.exchangeRate],
        detailsJson = row[CosmeticSettingsTable.detailsJson],
    )
}

class ExposedCosmeticSessionFileRepository(private val database: Database) : CosmeticSessionFileRepository {
    override suspend fun insert(file: CosmeticSessionFile) {
        query(database) {
            CosmeticSessionFilesTable.insert {
                it[id] = file.id
                it[clinicId] = file.clinicId
                it[sessionId] = file.sessionId
                it[kind] = file.kind
                it[originalFileName] = file.originalFileName
                it[contentType] = file.contentType
                it[sizeBytes] = file.sizeBytes
                it[storagePath] = file.storagePath
                it[createdAt] = file.createdAt
            }
        }
    }

    override suspend fun findById(id: String): CosmeticSessionFile? = query(database) {
        CosmeticSessionFilesTable.selectAll().where { CosmeticSessionFilesTable.id eq id }.map(::toFile).singleOrNull()
    }

    override suspend fun listForSession(sessionId: String): List<CosmeticSessionFile> = query(database) {
        CosmeticSessionFilesTable.selectAll().where { CosmeticSessionFilesTable.sessionId eq sessionId }.map(::toFile)
    }

    override suspend fun delete(id: String) {
        query(database) { CosmeticSessionFilesTable.deleteWhere { CosmeticSessionFilesTable.id eq id } }
    }

    private fun toFile(row: ResultRow) = CosmeticSessionFile(
        id = row[CosmeticSessionFilesTable.id],
        clinicId = row[CosmeticSessionFilesTable.clinicId],
        sessionId = row[CosmeticSessionFilesTable.sessionId],
        kind = row[CosmeticSessionFilesTable.kind],
        originalFileName = row[CosmeticSessionFilesTable.originalFileName],
        contentType = row[CosmeticSessionFilesTable.contentType],
        sizeBytes = row[CosmeticSessionFilesTable.sizeBytes],
        storagePath = row[CosmeticSessionFilesTable.storagePath],
        createdAt = row[CosmeticSessionFilesTable.createdAt],
    )
}
