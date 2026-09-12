package com.clinicsystem.identity.clinic

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedClinicRepository(private val database: Database) : ClinicRepository {

    override suspend fun insert(clinic: Clinic) {
        query {
            ClinicsTable.insert {
                it[id] = clinic.id
                it[name] = clinic.name
                it[isActive] = clinic.isActive
                it[address] = clinic.address
                it[phone] = clinic.phone
                it[settingsJson] = clinic.settingsJson
                it[createdAt] = clinic.createdAt
            }
        }
    }

    override suspend fun findById(id: String): Clinic? = query {
        ClinicsTable.selectAll().where { ClinicsTable.id eq id }.map(::toClinic).singleOrNull()
    }

    override suspend fun listAll(): List<Clinic> = query {
        ClinicsTable.selectAll().map(::toClinic)
    }

    override suspend fun update(clinic: Clinic) {
        query {
            ClinicsTable.update({ ClinicsTable.id eq clinic.id }) {
                it[name] = clinic.name
                it[isActive] = clinic.isActive
                it[address] = clinic.address
                it[phone] = clinic.phone
                it[settingsJson] = clinic.settingsJson
            }
        }
    }

    override suspend fun count(): Long = query {
        ClinicsTable.selectAll().count()
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toClinic(row: ResultRow) = Clinic(
        id = row[ClinicsTable.id],
        name = row[ClinicsTable.name],
        isActive = row[ClinicsTable.isActive],
        address = row[ClinicsTable.address],
        phone = row[ClinicsTable.phone],
        settingsJson = row[ClinicsTable.settingsJson],
        createdAt = row[ClinicsTable.createdAt],
    )
}
