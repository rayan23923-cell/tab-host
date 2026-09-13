package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.AppointmentResponse
import com.clinicsystem.api.dto.CreateAppointmentRequest
import com.clinicsystem.api.dto.UpdateAppointmentRequest
import com.clinicsystem.api.dto.UpdateAppointmentStatusRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.appointments.Appointment
import com.clinicsystem.appointments.AppointmentService
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route

/** This project's own permission name — there's no existing Flutter client screen to mirror
 * for appointments (see `Appointment`'s doc comment), unlike every other domain here. */
private const val PERMISSION_APPOINTMENTS = "appointments"

fun Route.appointmentRoutes(appointments: AppointmentService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/appointments") {
        get {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(appointments.listAppointments(clinicId).map { it.toResponse() })
        }

        // Not just a convenience query: this is the exact endpoint a reminder scheduler (e.g. a
        // periodic job in clinic-host driving SmsReminderSender) calls to find out what to send
        // — see AppointmentService.dueForReminder's doc comment for the "due" definition.
        get("/due-reminders") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val withinHours = call.request.queryParameters["withinHours"]?.toLongOrNull() ?: 24L
            call.respond(appointments.dueForReminder(clinicId, withinHours).map { it.toResponse() })
        }

        post {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<CreateAppointmentRequest>()

            if (request.patientName.isBlank()) {
                throw AppException.Validation(code = "INVALID_PATIENT_NAME", message = "Patient name must not be blank")
            }

            val appointment = appointments.createAppointment(
                clinicId = clinicId,
                patientId = request.patientId,
                patientName = request.patientName,
                doctorId = request.doctorId,
                doctorName = request.doctorName,
                scheduledAt = request.scheduledAt,
                durationMinutes = request.durationMinutes,
                notes = request.notes,
                createdById = caller.id,
                id = request.id,
            )
            call.respond(HttpStatusCode.Created, appointment.toResponse())
        }

        get("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(call.findAppointmentInClinic(appointments, clinicId).toResponse())
        }

        put("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findAppointmentInClinic(appointments, clinicId)
            val request = call.receive<UpdateAppointmentRequest>()
            call.respond(
                appointments.updateDetails(
                    id = existing.id,
                    patientId = request.patientId,
                    patientName = request.patientName,
                    doctorId = request.doctorId,
                    doctorName = request.doctorName,
                    scheduledAt = request.scheduledAt,
                    durationMinutes = request.durationMinutes,
                    notes = request.notes,
                ).toResponse(),
            )
        }

        put("/{id}/status") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findAppointmentInClinic(appointments, clinicId)
            val request = call.receive<UpdateAppointmentStatusRequest>()
            call.respond(appointments.updateStatus(existing.id, request.status).toResponse())
        }

        put("/{id}/reminder-sent") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findAppointmentInClinic(appointments, clinicId)
            call.respond(appointments.markReminderSent(existing.id).toResponse())
        }

        delete("/{id}") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_APPOINTMENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val existing = call.findAppointmentInClinic(appointments, clinicId)
            appointments.deleteAppointment(existing.id)
            call.respond(HttpStatusCode.NoContent)
        }
    }
}

private suspend fun ApplicationCall.findAppointmentInClinic(appointments: AppointmentService, clinicId: String): Appointment {
    val id = parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing appointment id")
    val appointment = appointments.getAppointment(id)
    if (appointment.clinicId != clinicId) {
        throw AppException.NotFound(code = "APPOINTMENT_NOT_FOUND", message = "Appointment not found")
    }
    return appointment
}

private fun ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")

private fun Appointment.toResponse() = AppointmentResponse(
    id = id,
    clinicId = clinicId,
    patientId = patientId,
    patientName = patientName,
    doctorId = doctorId,
    doctorName = doctorName,
    scheduledAt = scheduledAt,
    durationMinutes = durationMinutes,
    status = status,
    notes = notes,
    reminderSentAt = reminderSentAt,
    createdById = createdById,
    createdAt = createdAt,
    updatedAt = updatedAt,
)
