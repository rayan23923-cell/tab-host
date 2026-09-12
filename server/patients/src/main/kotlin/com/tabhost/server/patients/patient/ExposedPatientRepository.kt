package com.tabhost.server.patients.patient

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedPatientRepository(private val database: Database) : PatientRepository {

    override suspend fun findById(id: String): Patient? = query {
        PatientsTable.selectAll().where { PatientsTable.id eq id }.map(::toPatient).singleOrNull()
    }

    override suspend fun insert(patient: Patient) {
        query {
            PatientsTable.insert {
                it[id] = patient.id
                it[fullName] = patient.fullName
                it[dateOfBirth] = patient.dateOfBirth
                it[gender] = patient.gender.name
                it[nationalId] = patient.nationalId
                it[isActive] = patient.isActive
                it[createdAt] = patient.createdAt
                it[updatedAt] = patient.updatedAt
            }
        }
    }

    override suspend fun update(patient: Patient) {
        query {
            PatientsTable.update({ PatientsTable.id eq patient.id }) {
                it[fullName] = patient.fullName
                it[dateOfBirth] = patient.dateOfBirth
                it[gender] = patient.gender.name
                it[nationalId] = patient.nationalId
                it[isActive] = patient.isActive
                it[updatedAt] = patient.updatedAt
            }
        }
    }

    override suspend fun listAll(): List<Patient> = query {
        PatientsTable.selectAll().map(::toPatient)
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toPatient(row: ResultRow) = Patient(
        id = row[PatientsTable.id],
        fullName = row[PatientsTable.fullName],
        dateOfBirth = row[PatientsTable.dateOfBirth],
        gender = Gender.valueOf(row[PatientsTable.gender]),
        nationalId = row[PatientsTable.nationalId],
        isActive = row[PatientsTable.isActive],
        createdAt = row[PatientsTable.createdAt],
        updatedAt = row[PatientsTable.updatedAt],
    )
}
