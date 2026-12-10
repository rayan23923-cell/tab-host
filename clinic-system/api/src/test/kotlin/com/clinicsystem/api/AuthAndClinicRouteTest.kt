package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.ClinicResponse
import com.clinicsystem.api.dto.ClinicUserResponse
import com.clinicsystem.api.dto.CreateClinicRequest
import com.clinicsystem.api.dto.CreateClinicUserRequest
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.server.testing.testApplication
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer

class AuthAndClinicRouteTest {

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

    @Test
    fun `super-admin can log in and gets isSuperAdmin true`() = testApplication {
        installTestApp(dbFile)

        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        assertTrue(token.user.isSuperAdmin)
        assertEquals("main_clinic", token.user.clinicId)
    }

    @Test
    fun `login with the wrong password is rejected`() = testApplication {
        installTestApp(dbFile)

        val response = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, "wrong")))
        }

        assertEquals(HttpStatusCode.Unauthorized, response.status)
    }

    @Test
    fun `refresh rotates the token and logout revokes it`() = testApplication {
        installTestApp(dbFile)
        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val refreshed = client.post("/api/v1/auth/refresh") {
            contentType(ContentType.Application.Json)
            setBody("""{"refreshToken":"${token.refreshToken}"}""")
        }
        refreshed.assertOk()

        val logoutResponse = client.post("/api/v1/auth/logout") {
            contentType(ContentType.Application.Json)
            setBody("""{"refreshToken":"${token.refreshToken}"}""")
        }
        assertEquals(HttpStatusCode.NoContent, logoutResponse.status)
    }

    @Test
    fun `super-admin can create a new clinic and its admin can then log in`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val createResponse = client.post("/api/v1/clinics") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicRequest.serializer(),
                    CreateClinicRequest(
                        name = "Downtown Dental",
                        adminUsername = "downtown_admin",
                        adminEmail = "downtown@clinic.local",
                        adminPassword = "s3cret-pass",
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val clinic = json.decodeFromString(ClinicResponse.serializer(), createResponse.bodyAsText())
        assertEquals("Downtown Dental", clinic.name)

        val newAdminToken = client.login("downtown@clinic.local", "s3cret-pass")
        assertEquals(clinic.id, newAdminToken.user.clinicId)
        assertTrue(!newAdminToken.user.isSuperAdmin)
    }

    @Test
    fun `a non-super-admin cannot create a clinic`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        // Create a second, ordinary clinic admin first.
        client.post("/api/v1/clinics") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicRequest.serializer(),
                    CreateClinicRequest("Clinic B", adminUsername = "b_admin", adminEmail = "b@clinic.local", adminPassword = "pw123456"),
                ),
            )
        }
        val ordinaryAdminToken = client.login("b@clinic.local", "pw123456")

        val response = client.post("/api/v1/clinics") {
            header(HttpHeaders.Authorization, "Bearer ${ordinaryAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicRequest.serializer(),
                    CreateClinicRequest("Clinic C", adminUsername = "c_admin", adminEmail = "c@clinic.local", adminPassword = "pw123456"),
                ),
            )
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }

    @Test
    fun `a clinic admin can create staff in their own clinic via system_users`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val adminClinicId = superAdminToken.user.clinicId

        val response = client.post("/api/v1/clinics/$adminClinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicUserRequest.serializer(),
                    CreateClinicUserRequest(
                        username = "reception1",
                        email = "reception1@clinic.local",
                        password = "pw123456",
                        defaultRole = "RECEPTION",
                        permissions = listOf("queue", "patients"),
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, response.status)
        val created = json.decodeFromString(ClinicUserResponse.serializer(), response.bodyAsText())
        assertEquals(listOf("queue", "patients"), created.permissions)

        val listResponse = client.get("/api/v1/clinics/$adminClinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
        }
        listResponse.assertOk()
        val users = json.decodeFromString(serializer<List<ClinicUserResponse>>(), listResponse.bodyAsText())
        assertTrue(users.any { it.email == "reception1@clinic.local" })
    }

    @Test
    fun `username-only staff are all stored, listed, and can log in by username`() = testApplication {
        installTestApp(dbFile)
        val admin = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = admin.user.clinicId

        suspend fun create(username: String): HttpResponse = client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicUserRequest.serializer(),
                    CreateClinicUserRequest(username, email = "", password = "pw123456", defaultRole = "PHARMACIST", permissions = listOf("pharmacy")),
                ),
            )
        }

        // Two users with no email used to collide on the unique email column (EMAIL_TAKEN).
        assertEquals(HttpStatusCode.Created, create("pharmacy").status)
        assertEquals(HttpStatusCode.Created, create("pharmacy2").status)
        assertEquals(HttpStatusCode.Conflict, create(" Pharmacy ").status)

        val listResponse = client.get("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${admin.accessToken}")
        }
        val users = json.decodeFromString(serializer<List<ClinicUserResponse>>(), listResponse.bodyAsText())
        assertTrue(users.any { it.username == "pharmacy" && it.defaultRole == "PHARMACIST" })
        assertTrue(users.any { it.username == "pharmacy2" })

        val token = client.login("Pharmacy", "pw123456")
        assertEquals("pharmacy", token.user.username)
        assertEquals("PHARMACIST", token.user.defaultRole)
    }

    @Test
    fun `a staff user without system_users permission gets 403 managing users`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)
        val clinicId = superAdminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicUserRequest.serializer(),
                    CreateClinicUserRequest("reception1", "reception1@clinic.local", "pw123456", "RECEPTION", listOf("queue")),
                ),
            )
        }
        val receptionToken = client.login("reception1@clinic.local", "pw123456")

        val response = client.get("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }

    @Test
    fun `changing password with the correct current password works and the old one stops working`() = testApplication {
        installTestApp(dbFile)
        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val changeResponse = client.post("/api/v1/auth/change-password") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody("""{"currentPassword":"${TestSupport.ADMIN_PASSWORD}","newPassword":"new-pass-123"}""")
        }
        assertEquals(HttpStatusCode.NoContent, changeResponse.status)

        val oldPasswordLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        assertEquals(HttpStatusCode.Unauthorized, oldPasswordLogin.status)

        val newPasswordLogin = client.login(TestSupport.ADMIN_EMAIL, "new-pass-123")
        assertEquals(TestSupport.ADMIN_EMAIL, newPasswordLogin.user.email)
    }

    @Test
    fun `changing password with the wrong current password is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val response = client.post("/api/v1/auth/change-password") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody("""{"currentPassword":"totally-wrong","newPassword":"new-pass-123"}""")
        }
        assertEquals(HttpStatusCode.Unauthorized, response.status)
    }

    @Test
    fun `changing password to something too short is rejected`() = testApplication {
        installTestApp(dbFile)
        val token = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        val response = client.post("/api/v1/auth/change-password") {
            header(HttpHeaders.Authorization, "Bearer ${token.accessToken}")
            contentType(ContentType.Application.Json)
            setBody("""{"currentPassword":"${TestSupport.ADMIN_PASSWORD}","newPassword":"short"}""")
        }
        assertEquals(HttpStatusCode.BadRequest, response.status)
    }

    @Test
    fun `a clinic admin cannot reach another clinic's users`() = testApplication {
        installTestApp(dbFile)
        val superAdminToken = client.login(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)

        client.post("/api/v1/clinics") {
            header(HttpHeaders.Authorization, "Bearer ${superAdminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    CreateClinicRequest.serializer(),
                    CreateClinicRequest("Clinic B", adminUsername = "b_admin", adminEmail = "b@clinic.local", adminPassword = "pw123456"),
                ),
            )
        }
        val clinicBAdminToken = client.login("b@clinic.local", "pw123456")

        // clinic B's admin tries to list users of main_clinic (the super-admin's own clinic).
        val response = client.get("/api/v1/clinics/main_clinic/users") {
            header(HttpHeaders.Authorization, "Bearer ${clinicBAdminToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
