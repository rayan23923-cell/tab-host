package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.ClinicUserResponse
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.forms.MultiPartFormDataContent
import io.ktor.client.request.forms.formData
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsBytes
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.Headers
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json

class UserProfileImageRouteTest {

    private lateinit var dbFile: File
    private val json = Json { ignoreUnknownKeys = true }

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    private suspend fun HttpClient.login(email: String, password: String): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(email, password)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    private fun HttpResponse.assertOk() = assertEquals(HttpStatusCode.OK, status)

    private suspend fun HttpClient.uploadAvatar(url: String, auth: String, bytes: ByteArray): HttpResponse =
        put(url) {
            header(HttpHeaders.Authorization, auth)
            setBody(
                MultiPartFormDataContent(
                    formData {
                        append(
                            "file",
                            bytes,
                            Headers.build {
                                append(HttpHeaders.ContentType, "image/png")
                                append(HttpHeaders.ContentDisposition, "filename=\"avatar.png\"")
                            },
                        )
                    },
                ),
            )
        }

    @Test
    fun `a user can upload, view, and delete their own avatar`() = testApplication {
        installTestApp(dbFile)
        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId
        val url = "/api/v1/clinics/$clinicId/users/${token.user.id}/profile-image"

        val bytes = byteArrayOf(0x11, 0x22, 0x33)
        val uploadResponse = client.uploadAvatar(url, auth, bytes)
        assertEquals(HttpStatusCode.OK, uploadResponse.status)
        val updated = json.decodeFromString(ClinicUserResponse.serializer(), uploadResponse.bodyAsText())
        assertEquals(url, updated.profileImage)

        val downloadResponse = client.get(url) { header(HttpHeaders.Authorization, auth) }
        downloadResponse.assertOk()
        assertEquals(bytes.toList(), downloadResponse.bodyAsBytes().toList())

        val deleteResponse = client.delete(url) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)

        val afterDelete = client.get(url) { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NotFound, afterDelete.status)
    }

    @Test
    fun `an admin can upload another staff member's avatar, but a non-admin peer cannot`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val adminAuth = "Bearer ${adminToken.accessToken}"
        val clinicId = adminToken.user.clinicId

        val createReception = client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, adminAuth)
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception1","email":"reception1@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["queue"]}""",
            )
        }
        val reception = json.decodeFromString(ClinicUserResponse.serializer(), createReception.bodyAsText())
        val receptionLogin = client.login("reception1@clinic.local", "pw123456")
        val receptionAuth = "Bearer ${receptionLogin.accessToken}"

        val url = "/api/v1/clinics/$clinicId/users/${reception.id}/profile-image"

        // Admin manages the reception user's avatar on their behalf.
        val adminUpload = client.uploadAvatar(url, adminAuth, byteArrayOf(1, 2, 3))
        assertEquals(HttpStatusCode.OK, adminUpload.status)

        // A second, non-admin peer may not touch someone else's avatar.
        val createPeer = client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, adminAuth)
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception2","email":"reception2@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["queue"]}""",
            )
        }
        json.decodeFromString(ClinicUserResponse.serializer(), createPeer.bodyAsText())
        val peerLogin = client.login("reception2@clinic.local", "pw123456")
        val peerAuth = "Bearer ${peerLogin.accessToken}"

        val peerUpload = client.uploadAvatar(url, peerAuth, byteArrayOf(9, 9))
        assertEquals(HttpStatusCode.Forbidden, peerUpload.status)

        // Any clinic member (including the peer) can still view a colleague's avatar.
        val peerView = client.get(url) { header(HttpHeaders.Authorization, peerAuth) }
        peerView.assertOk()

        // The reception user themselves can also replace their own avatar.
        val selfUpload = client.uploadAvatar(url, receptionAuth, byteArrayOf(4, 4))
        assertEquals(HttpStatusCode.OK, selfUpload.status)
    }
}
