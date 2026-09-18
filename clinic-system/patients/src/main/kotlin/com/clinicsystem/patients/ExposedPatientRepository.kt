package com.clinicsystem.patients

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedPatientRepository(private val database: Database) : PatientRepository {

    override suspend fun insert(patient: Patient) {
        query {
            PatientsTable.insert {
                it[id] = patient.id
                it[clinicId] = patient.clinicId
                it[name] = patient.name
                it[age] = patient.age
                it[sex] = patient.sex
                it[phone] = patient.phone
                it[address] = patient.address
                it[email] = patient.email
                it[medicalHistory] = patient.medicalHistory
                it[allergies] = patient.allergies
                it[currentMedications] = patient.currentMedications
                it[chiefComplaint] = patient.chiefComplaint
                it[diagnosis] = patient.diagnosis
                it[additionalExamNotes] = patient.additionalExamNotes
                it[maritalStatus] = patient.maritalStatus
                it[isPregnant] = patient.isPregnant
                it[occupation] = patient.occupation
                it[referralDoctor] = patient.referralDoctor
                it[drugSensitivity] = patient.drugSensitivity
                it[appointmentDoctor] = patient.appointmentDoctor
                it[appointmentDoctorId] = patient.appointmentDoctorId
                it[appointmentStatus] = patient.appointmentStatus
                it[appointmentNotes] = patient.appointmentNotes
                it[appointmentRoom] = patient.appointmentRoom
                it[isArchived] = patient.isArchived
                it[createdById] = patient.createdById
                it[sharedWithDoctorIds] = encodeDoctorIds(patient.sharedWithDoctorIds)
                it[nextVisit] = patient.nextVisit
                it[nextVisitEnd] = patient.nextVisitEnd
                it[clinicalDataJson] = patient.clinicalDataJson
                it[createdAt] = patient.createdAt
                it[updatedAt] = patient.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): Patient? = query {
        PatientsTable.selectAll().where { PatientsTable.id eq id }.map(::toPatient).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String, includeArchived: Boolean): List<Patient> = query {
        val condition = if (includeArchived) {
            PatientsTable.clinicId eq clinicId
        } else {
            (PatientsTable.clinicId eq clinicId) and (PatientsTable.isArchived eq false)
        }
        PatientsTable.selectAll().where { condition }.map(::toPatient)
    }

    override suspend fun update(patient: Patient) {
        query {
            PatientsTable.update({ PatientsTable.id eq patient.id }) {
                it[name] = patient.name
                it[age] = patient.age
                it[sex] = patient.sex
                it[phone] = patient.phone
                it[address] = patient.address
                it[email] = patient.email
                it[medicalHistory] = patient.medicalHistory
                it[allergies] = patient.allergies
                it[currentMedications] = patient.currentMedications
                it[chiefComplaint] = patient.chiefComplaint
                it[diagnosis] = patient.diagnosis
                it[additionalExamNotes] = patient.additionalExamNotes
                it[maritalStatus] = patient.maritalStatus
                it[isPregnant] = patient.isPregnant
                it[occupation] = patient.occupation
                it[referralDoctor] = patient.referralDoctor
                it[drugSensitivity] = patient.drugSensitivity
                it[appointmentDoctor] = patient.appointmentDoctor
                it[appointmentDoctorId] = patient.appointmentDoctorId
                it[appointmentStatus] = patient.appointmentStatus
                it[appointmentNotes] = patient.appointmentNotes
                it[appointmentRoom] = patient.appointmentRoom
                it[isArchived] = patient.isArchived
                it[sharedWithDoctorIds] = encodeDoctorIds(patient.sharedWithDoctorIds)
                it[nextVisit] = patient.nextVisit
                it[nextVisitEnd] = patient.nextVisitEnd
                it[clinicalDataJson] = patient.clinicalDataJson
                it[updatedAt] = patient.updatedAt
            }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toPatient(row: ResultRow) = Patient(
        id = row[PatientsTable.id],
        clinicId = row[PatientsTable.clinicId],
        name = row[PatientsTable.name],
        age = row[PatientsTable.age],
        sex = row[PatientsTable.sex],
        phone = row[PatientsTable.phone],
        address = row[PatientsTable.address],
        email = row[PatientsTable.email],
        medicalHistory = row[PatientsTable.medicalHistory],
        allergies = row[PatientsTable.allergies],
        currentMedications = row[PatientsTable.currentMedications],
        chiefComplaint = row[PatientsTable.chiefComplaint],
        diagnosis = row[PatientsTable.diagnosis],
        additionalExamNotes = row[PatientsTable.additionalExamNotes],
        maritalStatus = row[PatientsTable.maritalStatus],
        isPregnant = row[PatientsTable.isPregnant],
        occupation = row[PatientsTable.occupation],
        referralDoctor = row[PatientsTable.referralDoctor],
        drugSensitivity = row[PatientsTable.drugSensitivity],
        appointmentDoctor = row[PatientsTable.appointmentDoctor],
        appointmentDoctorId = row[PatientsTable.appointmentDoctorId],
        appointmentStatus = row[PatientsTable.appointmentStatus],
        appointmentNotes = row[PatientsTable.appointmentNotes],
        appointmentRoom = row[PatientsTable.appointmentRoom],
        isArchived = row[PatientsTable.isArchived],
        createdById = row[PatientsTable.createdById],
        sharedWithDoctorIds = decodeDoctorIds(row[PatientsTable.sharedWithDoctorIds]),
        nextVisit = row[PatientsTable.nextVisit],
        nextVisitEnd = row[PatientsTable.nextVisitEnd],
        clinicalDataJson = row[PatientsTable.clinicalDataJson],
        createdAt = row[PatientsTable.createdAt],
        updatedAt = row[PatientsTable.updatedAt],
    )
}

private fun encodeDoctorIds(ids: List<String>): String = ids.joinToString(",")

private fun decodeDoctorIds(raw: String): List<String> =
    if (raw.isBlank()) emptyList() else raw.split(",").filter { it.isNotBlank() }
