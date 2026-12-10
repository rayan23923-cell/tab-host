package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PharmacyBatchResponse
import com.clinicsystem.api.dto.PharmacyDrugRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.PharmacyReceiptLineRequest
import com.clinicsystem.api.dto.PharmacyReceiptRequest
import com.clinicsystem.api.dto.PharmacyReturnLineRequest
import com.clinicsystem.api.dto.PharmacyReturnRequest
import com.clinicsystem.api.dto.PharmacySaleLineRequest
import com.clinicsystem.api.dto.PharmacySaleRequest
import com.clinicsystem.api.dto.PharmacySalesSummaryResponse
import com.clinicsystem.api.dto.PharmacyStockMovementResponse
import com.clinicsystem.api.dto.PharmacyStockOperationResponse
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
import java.time.LocalDate
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

class PharmacyStockRouteTest {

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

    private suspend fun HttpClient.loginAsAdmin(): TokenResponse {
        val response = post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest(TestSupport.ADMIN_EMAIL, TestSupport.ADMIN_PASSWORD)))
        }
        return json.decodeFromString(TokenResponse.serializer(), response.bodyAsText())
    }

    private suspend fun <T> HttpClient.postJson(path: String, auth: String, serializer: KSerializer<T>, body: T): HttpResponse =
        post(path) {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(serializer, body))
        }

    @Test
    fun `receive, scan, sell FEFO, return and report through the API`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId
        val base = "/api/v1/clinics/$clinicId"
        val soon = LocalDate.now().plusDays(20).toString()
        val later = LocalDate.now().plusDays(300).toString()

        val created = client.postJson(
            "$base/pharmacy-drugs", auth, PharmacyDrugRequest.serializer(),
            PharmacyDrugRequest(name = "Augmentin", sellingPrice = 15.0, barcode = "6221234500017", unitsPerPack = 2),
        )
        assertEquals(HttpStatusCode.Created, created.status)
        val drug = json.decodeFromString(PharmacyDrugResponse.serializer(), created.bodyAsText())
        assertEquals(2, drug.unitsPerPack)

        val scanned = client.get("$base/pharmacy-barcodes/6221234500017") { header(HttpHeaders.Authorization, auth) }
        assertEquals(drug.id, json.decodeFromString(PharmacyDrugResponse.serializer(), scanned.bodyAsText()).id)
        assertEquals(HttpStatusCode.NotFound, client.get("$base/pharmacy-barcodes/000") { header(HttpHeaders.Authorization, auth) }.status)

        val receipt = client.postJson(
            "$base/pharmacy-receipts", auth, PharmacyReceiptRequest.serializer(),
            PharmacyReceiptRequest(
                items = listOf(
                    PharmacyReceiptLineRequest(drug.id, "L1", later, 10, 9.0),
                    PharmacyReceiptLineRequest(drug.id, "S1", soon, 4, 8.0),
                ),
                invoiceNumber = "F-100",
            ),
        )
        assertEquals(HttpStatusCode.Created, receipt.status)
        val receiptBody = json.decodeFromString(PharmacyStockOperationResponse.serializer(), receipt.bodyAsText())
        assertEquals(14, receiptBody.drugs.single().quantity)
        assertEquals(soon, receiptBody.drugs.single().expirationDate)

        val tooMuch = client.postJson(
            "$base/pharmacy-sales", auth, PharmacySaleRequest.serializer(),
            PharmacySaleRequest(items = listOf(PharmacySaleLineRequest(drug.id, 99))),
        )
        assertEquals(HttpStatusCode.Conflict, tooMuch.status)

        val sale = client.postJson(
            "$base/pharmacy-sales", auth, PharmacySaleRequest.serializer(),
            PharmacySaleRequest(items = listOf(PharmacySaleLineRequest(drug.id, 6)), paymentMethod = "cash", id = "sale-abc"),
        )
        assertEquals(HttpStatusCode.Created, sale.status)
        val saleBody = json.decodeFromString(PharmacyStockOperationResponse.serializer(), sale.bodyAsText())
        assertEquals(listOf("S1" to 4, "L1" to 2), saleBody.allocations.map { it.batchNumber to it.quantity })
        assertEquals(45.0, saleBody.transaction.totalAmount)
        assertEquals(8, saleBody.drugs.single().quantity)

        val retry = client.postJson(
            "$base/pharmacy-sales", auth, PharmacySaleRequest.serializer(),
            PharmacySaleRequest(items = listOf(PharmacySaleLineRequest(drug.id, 6)), id = "sale-abc"),
        )
        assertEquals(HttpStatusCode.OK, retry.status)
        assertTrue(json.decodeFromString(PharmacyStockOperationResponse.serializer(), retry.bodyAsText()).duplicate)

        val returned = client.postJson(
            "$base/pharmacy-returns", auth, PharmacyReturnRequest.serializer(),
            PharmacyReturnRequest(saleId = "sale-abc", items = listOf(PharmacyReturnLineRequest(drug.id, 1))),
        )
        assertEquals(HttpStatusCode.Created, returned.status)

        val batches = json.decodeFromString(
            ListSerializer(PharmacyBatchResponse.serializer()),
            client.get("$base/pharmacy-batches?drugId=${drug.id}") { header(HttpHeaders.Authorization, auth) }.bodyAsText(),
        )
        assertEquals(9, batches.sumOf { it.quantity })

        val movements = json.decodeFromString(
            ListSerializer(PharmacyStockMovementResponse.serializer()),
            client.get("$base/pharmacy-movements?drugId=${drug.id}") { header(HttpHeaders.Authorization, auth) }.bodyAsText(),
        )
        assertEquals(setOf("receive", "sale", "return"), movements.map { it.type }.toSet())
        assertTrue(movements.all { it.userName != null })

        val summary = json.decodeFromString(
            PharmacySalesSummaryResponse.serializer(),
            client.get("$base/pharmacy-reports/summary") { header(HttpHeaders.Authorization, auth) }.bodyAsText(),
        )
        assertEquals(37.5, summary.netSales)
        assertEquals(1, summary.salesCount)
    }
}
