package com.clinicsystem.appointments

import com.clinicsystem.core.error.AppException
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class AppointmentServiceTest {

    private fun newService(): AppointmentService {
        val db = AppointmentsTestSupport.freshDatabase()
        return AppointmentService(ExposedAppointmentRepository(db))
    }

    private suspend fun AppointmentService.create(
        clinicId: String = "c1",
        patientName: String = "Sam",
        scheduledAt: String = Instant.now().plusSeconds(3600).toString(),
        id: String? = null,
    ) = createAppointment(
        clinicId = clinicId,
        patientId = null,
        patientName = patientName,
        doctorId = null,
        doctorName = null,
        scheduledAt = scheduledAt,
        durationMinutes = 30,
        notes = "",
        createdById = "u1",
        id = id,
    )

    @Test
    fun `creating an appointment defaults status to scheduled and reminderSentAt to null`() = runTest {
        val service = newService()

        val appointment = service.create()

        assertEquals("scheduled", appointment.status)
        assertNull(appointment.reminderSentAt)
        assertEquals(appointment, service.getAppointment(appointment.id))
    }

    @Test
    fun `getAppointment throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getAppointment("nope") }
    }

    @Test
    fun `createAppointment accepts a client-supplied id`() = runTest {
        val service = newService()
        val appointment = service.create(id = "client-uuid-1")
        assertEquals("client-uuid-1", appointment.id)
    }

    @Test
    fun `createAppointment rejects a client-supplied id that is already in use`() = runTest {
        val service = newService()
        service.create(id = "dup-id")

        val error = assertFailsWith<AppException.Conflict> { service.create(id = "dup-id") }
        assertTrue(error.code == "APPOINTMENT_ID_TAKEN")
    }

    @Test
    fun `createAppointment rejects a non-positive duration`() = runTest {
        val service = newService()
        assertFailsWith<IllegalArgumentException> {
            service.createAppointment(
                clinicId = "c1", patientId = null, patientName = "Sam", doctorId = null, doctorName = null,
                scheduledAt = Instant.now().toString(), durationMinutes = 0, notes = "", createdById = null,
            )
        }
    }

    @Test
    fun `updateStatus rejects an unknown status`() = runTest {
        val service = newService()
        val appointment = service.create()
        val error = assertFailsWith<AppException.Validation> { service.updateStatus(appointment.id, "bogus") }
        assertTrue(error.code == "INVALID_STATUS")
    }

    @Test
    fun `updateStatus changes status and bumps updatedAt`() = runTest {
        val service = newService()
        val appointment = service.create()

        val updated = service.updateStatus(appointment.id, "confirmed")

        assertEquals("confirmed", updated.status)
        assertTrue(updated.updatedAt >= appointment.updatedAt)
    }

    @Test
    fun `updateDetails changes the scheduled time and notes`() = runTest {
        val service = newService()
        val appointment = service.create()
        val newTime = Instant.now().plusSeconds(7200).toString()

        val updated = service.updateDetails(
            id = appointment.id, patientId = null, patientName = "Sam", doctorId = "d1", doctorName = "Dr. X",
            scheduledAt = newTime, durationMinutes = 45, notes = "bring x-rays",
        )

        assertEquals(newTime, updated.scheduledAt)
        assertEquals(45, updated.durationMinutes)
        assertEquals("bring x-rays", updated.notes)
        assertEquals("d1", updated.doctorId)
    }

    @Test
    fun `deleteAppointment removes it`() = runTest {
        val service = newService()
        val appointment = service.create()

        service.deleteAppointment(appointment.id)

        assertFailsWith<AppException.NotFound> { service.getAppointment(appointment.id) }
    }

    @Test
    fun `listAppointments only returns appointments for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", patientName = "A")
        service.create(clinicId = "c1", patientName = "B")
        service.create(clinicId = "c2", patientName = "C")

        assertEquals(2, service.listAppointments("c1").size)
        assertEquals(1, service.listAppointments("c2").size)
    }

    @Test
    fun `dueForReminder only returns upcoming appointments without a reminder yet`() = runTest {
        val service = newService()
        val soon = service.create(scheduledAt = Instant.now().plusSeconds(1800).toString()) // 30 min from now
        val farAway = service.create(scheduledAt = Instant.now().plusSeconds(1_000_000).toString())
        val past = service.create(scheduledAt = Instant.now().minusSeconds(3600).toString())

        val due = service.dueForReminder("c1", withinHours = 1)

        assertEquals(listOf(soon.id), due.map { it.id })
        assertTrue(farAway.id !in due.map { it.id })
        assertTrue(past.id !in due.map { it.id })
    }

    @Test
    fun `dueForReminder excludes appointments that already had a reminder sent`() = runTest {
        val service = newService()
        val appointment = service.create(scheduledAt = Instant.now().plusSeconds(1800).toString())

        service.markReminderSent(appointment.id)

        assertTrue(service.dueForReminder("c1", withinHours = 1).isEmpty())
    }

    @Test
    fun `dueForReminder excludes cancelled appointments`() = runTest {
        val service = newService()
        val appointment = service.create(scheduledAt = Instant.now().plusSeconds(1800).toString())

        service.updateStatus(appointment.id, "cancelled")

        assertTrue(service.dueForReminder("c1", withinHours = 1).isEmpty())
    }

    @Test
    fun `markReminderSent sets reminderSentAt`() = runTest {
        val service = newService()
        val appointment = service.create()

        val updated = service.markReminderSent(appointment.id)

        assertNotNull(updated.reminderSentAt)
    }
}
