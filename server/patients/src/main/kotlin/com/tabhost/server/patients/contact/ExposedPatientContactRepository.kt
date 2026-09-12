package com.tabhost.server.patients.contact

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.replace
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedPatientContactRepository(private val database: Database) : PatientContactRepository {

    override suspend fun findByPatientId(patientId: String): PatientContact? = query {
        PatientContactsTable.selectAll().where { PatientContactsTable.patientId eq patientId }
            .map(::toContact)
            .singleOrNull()
    }

    override suspend fun upsert(contact: PatientContact) {
        query {
            // SQLite REPLACE INTO: deletes then re-inserts on a primary-key conflict — exactly
            // "one contact row per patient" without a separate exists-check round trip.
            PatientContactsTable.replace {
                it[patientId] = contact.patientId
                it[phone] = contact.phone
                it[email] = contact.email
                it[address] = contact.address
                it[emergencyContactName] = contact.emergencyContactName
                it[emergencyContactPhone] = contact.emergencyContactPhone
            }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toContact(row: ResultRow) = PatientContact(
        patientId = row[PatientContactsTable.patientId],
        phone = row[PatientContactsTable.phone],
        email = row[PatientContactsTable.email],
        address = row[PatientContactsTable.address],
        emergencyContactName = row[PatientContactsTable.emergencyContactName],
        emergencyContactPhone = row[PatientContactsTable.emergencyContactPhone],
    )
}
