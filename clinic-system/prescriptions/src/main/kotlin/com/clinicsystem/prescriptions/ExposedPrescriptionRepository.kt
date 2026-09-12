package com.clinicsystem.prescriptions

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedPrescriptionRepository(private val database: Database) : PrescriptionRepository {

    override suspend fun insert(prescription: Prescription) {
        query {
            PrescriptionsTable.insert {
                it[id] = prescription.id
                it[clinicId] = prescription.clinicId
                it[patientId] = prescription.patientId
                it[patientName] = prescription.patientName
                it[age] = prescription.age
                it[sex] = prescription.sex
                it[notes] = prescription.notes
                it[prefix] = prescription.prefix
                it[suffix] = prescription.suffix
                it[requestedByDoctorId] = prescription.requestedByDoctorId
                it[requestedByDoctorName] = prescription.requestedByDoctorName
                it[status] = prescription.status
                it[date] = prescription.date
                it[drugsJson] = prescription.drugsJson
                it[createdById] = prescription.createdById
                it[createdAt] = prescription.createdAt
                it[updatedAt] = prescription.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): Prescription? = query {
        PrescriptionsTable.selectAll().where { PrescriptionsTable.id eq id }.map(::toPrescription).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<Prescription> = query {
        PrescriptionsTable.selectAll()
            .where { PrescriptionsTable.clinicId eq clinicId }
            .orderBy(PrescriptionsTable.date, SortOrder.DESC)
            .map(::toPrescription)
    }

    override suspend fun updateStatus(id: String, status: String, updatedAt: String) {
        query {
            PrescriptionsTable.update({ PrescriptionsTable.id eq id }) {
                it[PrescriptionsTable.status] = status
                it[PrescriptionsTable.updatedAt] = updatedAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query {
            PrescriptionsTable.deleteWhere { PrescriptionsTable.id eq id }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toPrescription(row: ResultRow) = Prescription(
        id = row[PrescriptionsTable.id],
        clinicId = row[PrescriptionsTable.clinicId],
        patientId = row[PrescriptionsTable.patientId],
        patientName = row[PrescriptionsTable.patientName],
        age = row[PrescriptionsTable.age],
        sex = row[PrescriptionsTable.sex],
        notes = row[PrescriptionsTable.notes],
        prefix = row[PrescriptionsTable.prefix],
        suffix = row[PrescriptionsTable.suffix],
        requestedByDoctorId = row[PrescriptionsTable.requestedByDoctorId],
        requestedByDoctorName = row[PrescriptionsTable.requestedByDoctorName],
        status = row[PrescriptionsTable.status],
        date = row[PrescriptionsTable.date],
        drugsJson = row[PrescriptionsTable.drugsJson],
        createdById = row[PrescriptionsTable.createdById],
        createdAt = row[PrescriptionsTable.createdAt],
        updatedAt = row[PrescriptionsTable.updatedAt],
    )
}
