package com.tabhost.client.ui

import com.tabhost.client.network.ClinicApiClient
import com.tabhost.client.network.ClinicWsClient
import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.AppointmentStatus
import com.tabhost.shared.model.ChatMessage
import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.model.DeviceRole
import com.tabhost.shared.model.FileMeta
import com.tabhost.shared.model.Patient
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** Connects to one discovered tablet host and keeps client-side caches in sync via REST + WS. */
class ClientSession(
    host: String,
    port: Int,
    private val deviceName: String,
    private val scope: CoroutineScope,
) {
    private val deviceId = "client-${UUID.randomUUID()}"
    private val baseUrl = "http://$host:$port"
    private val api = ClinicApiClient(baseUrl)
    private val ws = ClinicWsClient(host, port, DeviceInfo(deviceId, deviceName, DeviceRole.CLIENT))

    private val _patients = MutableStateFlow<List<Patient>>(emptyList())
    val patients: StateFlow<List<Patient>> = _patients.asStateFlow()

    private val _appointments = MutableStateFlow<List<Appointment>>(emptyList())
    val appointments: StateFlow<List<Appointment>> = _appointments.asStateFlow()

    private val _chat = MutableStateFlow<List<ChatMessage>>(emptyList())
    val chat: StateFlow<List<ChatMessage>> = _chat.asStateFlow()

    private val _files = MutableStateFlow<List<FileMeta>>(emptyList())
    val files: StateFlow<List<FileMeta>> = _files.asStateFlow()

    private val _presence = MutableStateFlow<List<DeviceInfo>>(emptyList())
    val presence: StateFlow<List<DeviceInfo>> = _presence.asStateFlow()

    init {
        scope.launch {
            runCatching { _patients.value = api.patients() }
            runCatching { _appointments.value = api.appointments() }
            runCatching { _files.value = api.files() }
        }
        scope.launch {
            ws.incoming(scope).collect { envelope -> apply(envelope) }
        }
    }

    private fun apply(envelope: WsEnvelope) {
        when (envelope.type) {
            WsType.PATIENT_UPSERT -> envelope.patient?.let { patient ->
                _patients.value = _patients.value.filterNot { it.id == patient.id } + patient
            }
            WsType.APPOINTMENT_UPSERT -> envelope.appointment?.let { appointment ->
                _appointments.value = _appointments.value.filterNot { it.id == appointment.id } + appointment
            }
            WsType.CHAT_MESSAGE -> envelope.chatMessage?.let { message ->
                _chat.value = _chat.value + message
            }
            WsType.FILE_ADDED -> envelope.fileMeta?.let { file ->
                _files.value = listOf(file) + _files.value.filterNot { it.id == file.id }
            }
            WsType.PRESENCE_UPDATE -> envelope.presence?.let { _presence.value = it }
            else -> {}
        }
    }

    fun addPatient(fullName: String, phone: String) {
        scope.launch {
            runCatching { api.upsertPatient(Patient(id = UUID.randomUUID().toString(), fullName = fullName, phone = phone)) }
        }
    }

    fun addAppointment(patientId: String, title: String, startTimeMillis: Long) {
        scope.launch {
            runCatching {
                api.upsertAppointment(
                    Appointment(
                        id = UUID.randomUUID().toString(),
                        patientId = patientId,
                        title = title,
                        startTimeMillis = startTimeMillis,
                        status = AppointmentStatus.SCHEDULED,
                    ),
                )
            }
        }
    }

    fun sendChat(body: String) {
        scope.launch {
            ws.send(
                WsEnvelope(
                    type = WsType.CHAT_MESSAGE,
                    chatMessage = ChatMessage(
                        id = UUID.randomUUID().toString(),
                        senderDeviceId = deviceId,
                        senderName = deviceName,
                        body = body,
                    ),
                ),
            )
        }
    }

    fun uploadFile(fileName: String, mimeType: String, bytes: ByteArray) {
        scope.launch { runCatching { api.uploadFile(deviceId, fileName, mimeType, bytes) } }
    }

    suspend fun downloadFile(fileId: String): ByteArray = api.downloadFile(fileId)

    fun close() {
        ws.shutdown()
        api.close()
    }
}
