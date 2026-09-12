package com.clinicsystem.patients

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedPatientFileRepository(private val database: Database) : PatientFileRepository {
    override suspend fun insert(file: PatientFile) {
        query {
            PatientFilesTable.insert {
                it[id] = file.id
                it[clinicId] = file.clinicId
                it[patientId] = file.patientId
                it[kind] = file.kind
                it[originalFileName] = file.originalFileName
                it[contentType] = file.contentType
                it[sizeBytes] = file.sizeBytes
                it[storagePath] = file.storagePath
                it[createdAt] = file.createdAt
            }
        }
    }

    override suspend fun findById(id: String): PatientFile? = query {
        PatientFilesTable.selectAll().where { PatientFilesTable.id eq id }.map(::toFile).singleOrNull()
    }

    override suspend fun listForPatient(patientId: String): List<PatientFile> = query {
        PatientFilesTable.selectAll().where { PatientFilesTable.patientId eq patientId }.map(::toFile)
    }

    override suspend fun delete(id: String) {
        query { PatientFilesTable.deleteWhere { PatientFilesTable.id eq id } }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toFile(row: ResultRow) = PatientFile(
        id = row[PatientFilesTable.id],
        clinicId = row[PatientFilesTable.clinicId],
        patientId = row[PatientFilesTable.patientId],
        kind = row[PatientFilesTable.kind],
        originalFileName = row[PatientFilesTable.originalFileName],
        contentType = row[PatientFilesTable.contentType],
        sizeBytes = row[PatientFilesTable.sizeBytes],
        storagePath = row[PatientFilesTable.storagePath],
        createdAt = row[PatientFilesTable.createdAt],
    )
}
