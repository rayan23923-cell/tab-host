package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.TokenResponse
import com.clinicsystem.api.routes.InvoiceImportParser
import com.clinicsystem.api.routes.PharmacyInvoiceImportResponse
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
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
import kotlin.test.assertNotNull
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive

class PharmacyInvoiceImportRouteTest {
    private lateinit var dbFile: File
    private val json = Json { ignoreUnknownKeys = true }

    @BeforeTest fun setUp() { dbFile = TestSupport.newTempDbFile() }
    @AfterTest fun tearDown() { dbFile.delete() }

    private val invoice = """
        Here is the JSON:
        ```json
        {"supplier": "مذخر أدوية الشفاء", "invoiceNumber": "S100570", "invoiceDate": "24/11/2026",
         "paymentMethod": "credit", "invoiceTotal": "169,000",
         "items": [
          {"name": "ForTuss Syrup 180g", "form": "Syrup", "manufacturer": "Otosan", "expiry": "01/03/2029", "quantity": 4, "bonus": 0, "price": "8,450", "total": "33,800"},
          {"name": "ForTuss Syrup 180g", "form": "Syrup", "manufacturer": "Otosan", "expiry": "2029-05-01", "quantity": 16, "bonus": 4, "price": 8450, "total": 135200}
         ]}
        ```
    """.trimIndent()

    @Test
    fun `parser reads lenient numbers and dates`() {
        assertEquals(11950.0, InvoiceImportParser.number(JsonPrimitive("11,950")))
        assertEquals(2.5, InvoiceImportParser.number(JsonPrimitive("2,5")))
        assertEquals(1234.5, InvoiceImportParser.number(JsonPrimitive("1,234.50")))
        assertEquals(35.0, InvoiceImportParser.number(JsonPrimitive("٣٥")))
        assertEquals("2028-12-01", InvoiceImportParser.parseDate("01/12/2028"))
        assertEquals("2027-03-27", InvoiceImportParser.parseDate("27/03/2027"))
        assertEquals("2028-05-31", InvoiceImportParser.parseDate("05/2028"))
        assertEquals("2029-03-01", InvoiceImportParser.parseDate("2029-03-01"))
        assertEquals("Tablet", InvoiceImportParser.formCategory("tab"))
        assertEquals("Suspension", InvoiceImportParser.formCategory("sus"))
    }

    @Test
    fun `dry run, import, then refuse the same invoice twice`() = testApplication {
        installTestApp(dbFile)
        val login = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        val token = json.decodeFromString(TokenResponse.serializer(), login.bodyAsText())
        val auth = "Bearer ${token.accessToken}"
        val path = "/api/v1/clinics/${token.user.clinicId}/pharmacy-invoice-import"

        val dry = client.post("$path?dryRun=true") { header(HttpHeaders.Authorization, auth); setBody(invoice) }
        assertEquals(HttpStatusCode.OK, dry.status, dry.bodyAsText())
        val plan = json.decodeFromString(PharmacyInvoiceImportResponse.serializer(), dry.bodyAsText())
        assertEquals(listOf("new", "name"), plan.lines.map { it.match })
        assertEquals(169000.0, plan.total)
        assertEquals(true, plan.supplierIsNew)

        val real = client.post(path) { header(HttpHeaders.Authorization, auth); setBody(invoice) }
        assertEquals(HttpStatusCode.Created, real.status, real.bodyAsText())
        val done = json.decodeFromString(PharmacyInvoiceImportResponse.serializer(), real.bodyAsText())
        // The second line matches the drug the first line created.
        assertEquals(1, done.createdDrugs)
        assertEquals(listOf("new", "name"), done.lines.map { it.match })
        assertNotNull(done.receipt)
        assertEquals(169000.0, done.receipt!!.transaction.totalAmount, 0.01)
        // 16 bought + 4 free: each pack costs 135200 / 20.
        assertEquals(6760.0, done.lines[1].purchasePrice)

        val drugs = json.decodeFromString(ListSerializer(PharmacyDrugResponse.serializer()),
            client.get("/api/v1/clinics/${token.user.clinicId}/pharmacy-drugs") { header(HttpHeaders.Authorization, auth) }.bodyAsText())
        assertEquals(24, drugs.single().quantity)

        val again = client.post(path) { header(HttpHeaders.Authorization, auth); setBody(invoice) }
        assertEquals(HttpStatusCode.Conflict, again.status)
    }
}
