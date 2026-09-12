package com.tabhost.server.patients.document

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedPatientDocumentRepository(private val database: Database) : PatientDocumentRepository {

    override suspend fun insert(document: PatientDocument) {
        query {
            PatientDocumentsTable.insert {
                it[id] = document.id
                it[patientId] = document.patientId
                it[fileName] = document.fileName
                it[mimeType] = document.mimeType
                it[sizeBytes] = document.sizeBytes
                it[storagePath] = document.storagePath
                it[uploadedByUserId] = document.uploadedByUserId
                it[uploadedAt] = document.uploadedAt
            }
        }
    }

    override suspend fun findById(id: String): PatientDocument? = query {
        PatientDocumentsTable.selectAll().where { PatientDocumentsTable.id eq id }.map(::toDocument).singleOrNull()
    }

    override suspend fun listForPatient(patientId: String): List<PatientDocument> = query {
        PatientDocumentsTable.selectAll()
            .where { PatientDocumentsTable.patientId eq patientId }
            .orderBy(PatientDocumentsTable.uploadedAt, SortOrder.DESC)
            .map(::toDocument)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toDocument(row: ResultRow) = PatientDocument(
        id = row[PatientDocumentsTable.id],
        patientId = row[PatientDocumentsTable.patientId],
        fileName = row[PatientDocumentsTable.fileName],
        mimeType = row[PatientDocumentsTable.mimeType],
        sizeBytes = row[PatientDocumentsTable.sizeBytes],
        storagePath = row[PatientDocumentsTable.storagePath],
        uploadedByUserId = row[PatientDocumentsTable.uploadedByUserId],
        uploadedAt = row[PatientDocumentsTable.uploadedAt],
    )
}
