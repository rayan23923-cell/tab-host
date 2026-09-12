package com.tabhost.client.network

import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.FileMeta
import com.tabhost.shared.model.Patient
import com.tabhost.shared.protocol.ApiRoutes
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.request.forms.MultiPartFormDataContent
import io.ktor.client.request.forms.formData
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsBytes
import io.ktor.http.ContentType
import io.ktor.http.Headers
import io.ktor.http.HttpHeaders
import io.ktor.http.contentType
import io.ktor.serialization.kotlinx.json.json

/** Talks to the tablet host's REST endpoints once its address is known (from NSD or manual entry). */
class ClinicApiClient(private val baseUrl: String) {
    private val http = HttpClient(CIO) {
        install(ContentNegotiation) { json() }
    }

    suspend fun patients(): List<Patient> = http.get("$baseUrl${ApiRoutes.PATIENTS}").body()

    suspend fun upsertPatient(patient: Patient): Patient =
        http.post("$baseUrl${ApiRoutes.PATIENTS}") {
            contentType(ContentType.Application.Json)
            setBody(patient)
        }.body()

    suspend fun appointments(): List<Appointment> = http.get("$baseUrl${ApiRoutes.APPOINTMENTS}").body()

    suspend fun upsertAppointment(appointment: Appointment): Appointment =
        http.post("$baseUrl${ApiRoutes.APPOINTMENTS}") {
            contentType(ContentType.Application.Json)
            setBody(appointment)
        }.body()

    suspend fun files(): List<FileMeta> = http.get("$baseUrl${ApiRoutes.FILES}").body()

    suspend fun uploadFile(deviceId: String, fileName: String, mimeType: String, bytes: ByteArray): FileMeta =
        http.post("$baseUrl${ApiRoutes.FILE_UPLOAD}") {
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append("deviceId", deviceId)
                        append("file", bytes, Headers.build {
                            append(HttpHeaders.ContentType, mimeType)
                            append(HttpHeaders.ContentDisposition, "filename=\"$fileName\"")
                        })
                    },
                ),
            )
        }.body()

    suspend fun downloadFile(fileId: String): ByteArray =
        http.get("$baseUrl${ApiRoutes.fileDownload(fileId)}").bodyAsBytes()

    fun close() = http.close()
}
