package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.license.FakeLicensePortal
import com.clinicsystem.api.license.LicenseManager
import com.clinicsystem.api.license.MachineId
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
import kotlin.test.assertNotEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class LicenseRouteTest {
    private val day = 24L * 60 * 60 * 1000
    private val json = Json { ignoreUnknownKeys = true }
    private lateinit var dbFile: File
    private var now = 1_800_000_000_000L
    private val portal = FakeLicensePortal()

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
        File(dbFile.parentFile, dbFile.nameWithoutExtension + "-license.json").delete()
    }

    private fun license(dataSource: javax.sql.DataSource) = LicenseManager(
        File(dbFile.parentFile, dbFile.nameWithoutExtension + "-license.json"),
        dataSource,
        MachineId.fromFingerprint("route-test"),
        portal,
        clock = { now },
        machineName = "test",
    )

    private suspend fun HttpClient.token(): String {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        assertEquals(HttpStatusCode.OK, response.status)
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText()).accessToken
    }

    private suspend fun HttpResponse.errorCode(): String? =
        runCatching { json.parseToJsonElement(bodyAsText()).jsonObject["error"]!!.jsonObject["code"]!!.jsonPrimitive.content }.getOrNull()

    private suspend fun HttpResponse.field(name: String): String =
        json.parseToJsonElement(bodyAsText()).jsonObject[name]!!.jsonPrimitive.content

    private suspend fun HttpClient.createClinic(token: String) = post("/api/v1/clinics") {
        header(HttpHeaders.Authorization, "Bearer $token")
        contentType(ContentType.Application.Json)
        val n = System.nanoTime()
        setBody("""{"name":"عيادة","adminUsername":"a$n","adminEmail":"a$n@clinic.local","adminPassword":"secret-pass-1"}""")
    }

    private suspend fun HttpClient.activate(token: String?, code: String) = post("/api/v1/license/activate") {
        token?.let { header(HttpHeaders.Authorization, "Bearer $it") }
        contentType(ContentType.Application.Json)
        setBody("""{"code":"$code"}""")
    }

    @Test
    fun `the trial allows everything and the status is public`() = testApplication {
        installTestApp(dbFile, license = ::license)
        val status = client.get("/api/v1/license")
        assertEquals(HttpStatusCode.OK, status.status)
        assertEquals("TRIAL", status.field("state"))
        assertEquals("14", status.field("trialDaysLeft"))
        val token = client.token()
        assertNotEquals("LICENSE_REQUIRED", client.createClinic(token).errorCode())
    }

    @Test
    fun `after the trial the server is read-only until activated`() = testApplication {
        installTestApp(dbFile, license = ::license)
        now += 15 * day
        val token = client.token()

        val write = client.createClinic(token)
        assertEquals(HttpStatusCode.Forbidden, write.status)
        assertEquals("LICENSE_REQUIRED", write.errorCode())
        val read = client.get("/api/v1/clinics") { header(HttpHeaders.Authorization, "Bearer $token") }
        assertEquals(HttpStatusCode.OK, read.status)
        assertEquals("EXPIRED", client.get("/api/v1/license").field("state"))

        // Only an admin activates.
        assertEquals(HttpStatusCode.Unauthorized, client.activate(null, "AAAA-BBBB-CCCC-DDDD").status)
        val refused = client.activate(token, "ZZZZ-ZZZZ-ZZZZ-ZZZZ")
        assertEquals(HttpStatusCode.BadRequest, refused.status)
        assertEquals("LICENSE_REFUSED", refused.errorCode())

        val activated = client.activate(token, "AAAA-BBBB-CCCC-DDDD")
        assertEquals(HttpStatusCode.OK, activated.status)
        assertEquals("ACTIVE", activated.field("state"))
        assertEquals(HttpStatusCode.Created, client.createClinic(token).status)
    }

    @Test
    fun `a server stopped in the portal serves nothing but sign-in and the licence`() = testApplication {
        installTestApp(dbFile, license = ::license)
        val token = client.token()
        assertEquals(HttpStatusCode.OK, client.activate(token, "AAAA-BBBB-CCCC-DDDD").status)

        portal.stopped = true
        val check = client.post("/api/v1/license/check") { header(HttpHeaders.Authorization, "Bearer $token") }
        assertEquals("STOPPED", check.field("state"))

        val read = client.get("/api/v1/clinics") { header(HttpHeaders.Authorization, "Bearer $token") }
        assertEquals(HttpStatusCode.Forbidden, read.status)
        assertEquals("SERVER_STOPPED", read.errorCode())
        assertEquals(HttpStatusCode.OK, client.get("/health").status)
        assertEquals("STOPPED", client.get("/api/v1/license").field("state"))
        client.token()

        portal.stopped = false
        client.post("/api/v1/license/check") { header(HttpHeaders.Authorization, "Bearer $token") }
        assertEquals(HttpStatusCode.OK, client.get("/api/v1/clinics") { header(HttpHeaders.Authorization, "Bearer $token") }.status)
    }
}
