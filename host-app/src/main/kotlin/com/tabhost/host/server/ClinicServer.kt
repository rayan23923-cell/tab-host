package com.tabhost.host.server

import com.tabhost.host.data.ClinicRepository
import com.tabhost.shared.protocol.ApiRoutes
import com.tabhost.shared.protocol.WsEnvelope
import com.tabhost.shared.protocol.WsType
import io.ktor.http.ContentDisposition
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.serialization.kotlinx.json.json
import io.ktor.server.application.Application
import io.ktor.server.application.call
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.embeddedServer
import io.ktor.server.engine.ApplicationEngine
import io.ktor.server.http.content.forEachPart
import io.ktor.server.plugins.contentnegotiation.ContentNegotiation
import io.ktor.server.plugins.statuspages.StatusPages
import io.ktor.server.request.receive
import io.ktor.server.request.receiveMultipart
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.Frame
import io.ktor.websocket.readText
import java.util.UUID
import kotlin.time.Duration.Companion.seconds

/** Wraps the embedded Ktor server so it can be started/stopped from a foreground service. */
class ClinicServer(
    private val repository: ClinicRepository,
    private val hub: ConnectionHub,
    private val port: Int = ApiRoutes.DEFAULT_PORT,
) {
    private var engine: ApplicationEngine? = null

    fun start() {
        if (engine != null) return
        engine = embeddedServer(CIO, port = port) {
            configure(repository, hub)
        }.start(wait = false)
    }

    fun stop() {
        engine?.stop(1000, 2000)
        engine = null
    }
}

private fun Application.configure(repository: ClinicRepository, hub: ConnectionHub) {
    install(ContentNegotiation) { json() }
    install(WebSockets) { pingPeriod = 15.seconds }
    install(StatusPages) {
        exception<Throwable> { call, cause ->
            call.respond(HttpStatusCode.InternalServerError, cause.message ?: "error")
        }
    }

    routing {
        get(ApiRoutes.PATIENTS) {
            call.respond(repository.allPatients())
        }
        post(ApiRoutes.PATIENTS) {
            val patient = call.receive<com.tabhost.shared.model.Patient>()
            repository.upsertPatient(patient)
            hub.broadcast(WsEnvelope(type = WsType.PATIENT_UPSERT, patient = patient))
            call.respond(HttpStatusCode.OK, patient)
        }

        get(ApiRoutes.APPOINTMENTS) {
            call.respond(repository.allAppointments())
        }
        post(ApiRoutes.APPOINTMENTS) {
            val appointment = call.receive<com.tabhost.shared.model.Appointment>()
            repository.upsertAppointment(appointment)
            hub.broadcast(WsEnvelope(type = WsType.APPOINTMENT_UPSERT, appointment = appointment))
            call.respond(HttpStatusCode.OK, appointment)
        }

        get(ApiRoutes.FILES) {
            call.respond(repository.allFiles())
        }
        post(ApiRoutes.FILE_UPLOAD) {
            var fileName = "upload.bin"
            var mimeType = "application/octet-stream"
            var deviceId = "unknown"
            var bytes: ByteArray? = null

            call.receiveMultipart().forEachPart { part ->
                when (part) {
                    is io.ktor.http.content.PartData.FormItem -> {
                        if (part.name == "deviceId") deviceId = part.value
                    }
                    is io.ktor.http.content.PartData.FileItem -> {
                        fileName = part.originalFileName ?: fileName
                        mimeType = part.contentType?.toString() ?: mimeType
                        bytes = part.streamProvider().readBytes()
                    }
                    else -> {}
                }
                part.dispose()
            }

            val data = bytes
            if (data == null) {
                call.respond(HttpStatusCode.BadRequest, "no file part")
                return@post
            }

            val meta = repository.storeFile(fileName, mimeType, deviceId, data)
            hub.broadcast(WsEnvelope(type = WsType.FILE_ADDED, fileMeta = meta))
            call.respond(HttpStatusCode.Created, meta)
        }
        get("${ApiRoutes.FILES}/{id}") {
            val id = call.parameters["id"] ?: return@get call.respond(HttpStatusCode.BadRequest)
            val found = repository.fileBytesFor(id)
                ?: return@get call.respond(HttpStatusCode.NotFound)
            val (meta, file) = found
            call.response.header(
                HttpHeaders.ContentDisposition,
                ContentDisposition.Attachment.withParameter(ContentDisposition.Parameters.FileName, meta.fileName)
                    .toString(),
            )
            call.respondBytes(file.readBytes(), ContentType.parse(meta.mimeType))
        }

        webSocket(ApiRoutes.WEBSOCKET) {
            val helloText = (incoming.receive() as? Frame.Text)?.readText()
            val helloEnvelope = helloText?.let { runCatching { WsEnvelope.decode(it) }.getOrNull() }
            val device = helloEnvelope?.hello
            if (helloEnvelope?.type != WsType.HELLO || device == null) {
                close()
                return@webSocket
            }

            hub.register(device, this)
            try {
                for (frame in incoming) {
                    if (frame !is Frame.Text) continue
                    val envelope = runCatching { WsEnvelope.decode(frame.readText()) }.getOrNull() ?: continue
                    when (envelope.type) {
                        WsType.CHAT_MESSAGE -> envelope.chatMessage?.let { message ->
                            val stamped = message.copy(id = message.id.ifBlank { UUID.randomUUID().toString() })
                            repository.addChatMessage(stamped)
                            hub.broadcast(WsEnvelope(type = WsType.CHAT_MESSAGE, chatMessage = stamped))
                        }
                        WsType.PATIENT_UPSERT -> envelope.patient?.let { patient ->
                            repository.upsertPatient(patient)
                            hub.broadcast(WsEnvelope(type = WsType.PATIENT_UPSERT, patient = patient), exceptDeviceId = device.deviceId)
                        }
                        WsType.APPOINTMENT_UPSERT -> envelope.appointment?.let { appointment ->
                            repository.upsertAppointment(appointment)
                            hub.broadcast(WsEnvelope(type = WsType.APPOINTMENT_UPSERT, appointment = appointment), exceptDeviceId = device.deviceId)
                        }
                        else -> {}
                    }
                }
            } finally {
                hub.unregister(device.deviceId)
            }
        }
    }
}
