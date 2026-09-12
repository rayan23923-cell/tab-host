package com.tabhost.host.ui

import com.tabhost.host.data.ClinicRepository
import com.tabhost.host.server.ConnectionHub
import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.AppointmentStatus
import com.tabhost.shared.model.ChatMessage
import com.tabhost.shared.model.Patient
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** Lets the host's own UI act like any other client of its embedded server: writes go through
 * the repository and are broadcast over the same WebSocket hub that remote devices use. */
class HostBridge(
    val repository: ClinicRepository,
    private val hub: ConnectionHub,
    private val scope: CoroutineScope,
) {
    private val deviceId = "host-ui"

    fun addPatient(fullName: String, phone: String) {
        val patient = Patient(id = UUID.randomUUID().toString(), fullName = fullName, phone = phone)
        emit(patient)
    }

    fun addAppointment(patientId: String, title: String, startTimeMillis: Long) {
        val appointment = Appointment(
            id = UUID.randomUUID().toString(),
            patientId = patientId,
            title = title,
            startTimeMillis = startTimeMillis,
            status = AppointmentStatus.SCHEDULED,
        )
        emit(appointment)
    }

    fun sendChat(senderName: String, body: String) {
        val message = ChatMessage(
            id = UUID.randomUUID().toString(),
            senderDeviceId = deviceId,
            senderName = senderName,
            body = body,
        )
        scope.launch {
            repository.addChatMessage(message)
            hub.broadcast(WsEnvelope(type = WsType.CHAT_MESSAGE, chatMessage = message))
        }
    }

    private fun emit(patient: Patient) {
        scope.launch {
            repository.upsertPatient(patient)
            hub.broadcast(WsEnvelope(type = WsType.PATIENT_UPSERT, patient = patient))
        }
    }

    private fun emit(appointment: Appointment) {
        scope.launch {
            repository.upsertAppointment(appointment)
            hub.broadcast(WsEnvelope(type = WsType.APPOINTMENT_UPSERT, appointment = appointment))
        }
    }
}
