package com.clinicsystem.appointments

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.greaterEq
import org.jetbrains.exposed.v1.core.isNull
import org.jetbrains.exposed.v1.core.lessEq
import org.jetbrains.exposed.v1.core.notInList
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedAppointmentRepository(private val database: Database) : AppointmentRepository {

    override suspend fun insert(appointment: Appointment) {
        query {
            AppointmentsTable.insert {
                it[id] = appointment.id
                it[clinicId] = appointment.clinicId
                it[patientId] = appointment.patientId
                it[patientName] = appointment.patientName
                it[doctorId] = appointment.doctorId
                it[doctorName] = appointment.doctorName
                it[scheduledAt] = appointment.scheduledAt
                it[durationMinutes] = appointment.durationMinutes
                it[status] = appointment.status
                it[notes] = appointment.notes
                it[reminderSentAt] = appointment.reminderSentAt
                it[createdById] = appointment.createdById
                it[createdAt] = appointment.createdAt
                it[updatedAt] = appointment.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): Appointment? = query {
        AppointmentsTable.selectAll().where { AppointmentsTable.id eq id }.map(::toAppointment).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<Appointment> = query {
        AppointmentsTable.selectAll()
            .where { AppointmentsTable.clinicId eq clinicId }
            .orderBy(AppointmentsTable.scheduledAt, SortOrder.ASC)
            .map(::toAppointment)
    }

    override suspend fun listDueForReminder(clinicId: String, fromInclusive: String, toInclusive: String): List<Appointment> = query {
        AppointmentsTable.selectAll()
            .where {
                (AppointmentsTable.clinicId eq clinicId) and
                    (AppointmentsTable.scheduledAt greaterEq fromInclusive) and
                    (AppointmentsTable.scheduledAt lessEq toInclusive) and
                    (AppointmentsTable.reminderSentAt.isNull()) and
                    (AppointmentsTable.status notInList CLOSED_STATUSES)
            }
            .orderBy(AppointmentsTable.scheduledAt, SortOrder.ASC)
            .map(::toAppointment)
    }

    override suspend fun updateDetails(
        id: String,
        patientId: String?,
        patientName: String,
        doctorId: String?,
        doctorName: String?,
        scheduledAt: String,
        durationMinutes: Int,
        notes: String,
        updatedAt: String,
    ) {
        query {
            AppointmentsTable.update({ AppointmentsTable.id eq id }) {
                it[AppointmentsTable.patientId] = patientId
                it[AppointmentsTable.patientName] = patientName
                it[AppointmentsTable.doctorId] = doctorId
                it[AppointmentsTable.doctorName] = doctorName
                it[AppointmentsTable.scheduledAt] = scheduledAt
                it[AppointmentsTable.durationMinutes] = durationMinutes
                it[AppointmentsTable.notes] = notes
                it[AppointmentsTable.updatedAt] = updatedAt
            }
        }
    }

    override suspend fun updateStatus(id: String, status: String, updatedAt: String) {
        query {
            AppointmentsTable.update({ AppointmentsTable.id eq id }) {
                it[AppointmentsTable.status] = status
                it[AppointmentsTable.updatedAt] = updatedAt
            }
        }
    }

    override suspend fun markReminderSent(id: String, sentAt: String) {
        query {
            AppointmentsTable.update({ AppointmentsTable.id eq id }) {
                it[reminderSentAt] = sentAt
            }
        }
    }

    override suspend fun delete(id: String) {
        query {
            AppointmentsTable.deleteWhere { AppointmentsTable.id eq id }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toAppointment(row: ResultRow) = Appointment(
        id = row[AppointmentsTable.id],
        clinicId = row[AppointmentsTable.clinicId],
        patientId = row[AppointmentsTable.patientId],
        patientName = row[AppointmentsTable.patientName],
        doctorId = row[AppointmentsTable.doctorId],
        doctorName = row[AppointmentsTable.doctorName],
        scheduledAt = row[AppointmentsTable.scheduledAt],
        durationMinutes = row[AppointmentsTable.durationMinutes],
        status = row[AppointmentsTable.status],
        notes = row[AppointmentsTable.notes],
        reminderSentAt = row[AppointmentsTable.reminderSentAt],
        createdById = row[AppointmentsTable.createdById],
        createdAt = row[AppointmentsTable.createdAt],
        updatedAt = row[AppointmentsTable.updatedAt],
    )

    companion object {
        private val CLOSED_STATUSES = listOf("completed", "cancelled", "no_show")
    }
}
