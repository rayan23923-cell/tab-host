package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.dto.LoginRequest
import com.clinicsystem.api.dto.PharmacyBoxRequest
import com.clinicsystem.api.dto.PharmacyBoxResponse
import com.clinicsystem.api.dto.PharmacyCategoryRequest
import com.clinicsystem.api.dto.PharmacyCategoryResponse
import com.clinicsystem.api.dto.PharmacyDrugRequest
import com.clinicsystem.api.dto.PharmacyDrugResponse
import com.clinicsystem.api.dto.PharmacySupplierRequest
import com.clinicsystem.api.dto.PharmacySupplierResponse
import com.clinicsystem.api.dto.PharmacyTransactionRequest
import com.clinicsystem.api.dto.PharmacyTransactionResponse
import com.clinicsystem.api.dto.RenamePharmacyBoxRequest
import com.clinicsystem.api.dto.RenamePharmacyCategoryRequest
import com.clinicsystem.api.dto.TokenResponse
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

class PharmacyRouteTest {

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

    private fun HttpResponse.assertOk() = assertEquals(HttpStatusCode.OK, status)

    @Test
    fun `admin can create a drug, sell it, and see stock deducted`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val drugResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-drugs") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyDrugRequest.serializer(), PharmacyDrugRequest(name = "Paracetamol", quantity = 100, sellingPrice = 2.0)))
        }
        assertEquals(HttpStatusCode.Created, drugResponse.status)
        val drug = json.decodeFromString(PharmacyDrugResponse.serializer(), drugResponse.bodyAsText())
        assertEquals(100, drug.quantity)

        val txResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-transactions") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(
                json.encodeToString(
                    PharmacyTransactionRequest.serializer(),
                    PharmacyTransactionRequest(
                        type = "sale",
                        items = buildJsonArray {
                            add(
                                buildJsonObject {
                                    put("drugId", drug.id)
                                    put("drugName", drug.name)
                                    put("quantity", 5)
                                    put("pricePerUnit", 2.0)
                                    put("subtotal", 10.0)
                                },
                            )
                        },
                        totalAmount = 10.0,
                        date = "2026-01-01T00:00:00Z",
                    ),
                ),
            )
        }
        assertEquals(HttpStatusCode.Created, txResponse.status)
        val tx = json.decodeFromString(PharmacyTransactionResponse.serializer(), txResponse.bodyAsText())
        assertEquals("sale", tx.type)

        // Client deducts stock with a follow-up PUT, same as PharmacyProvider.processSale does.
        val stockResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-drugs/${drug.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyDrugRequest.serializer(), PharmacyDrugRequest(name = "Paracetamol", quantity = 95, sellingPrice = 2.0)))
        }
        stockResponse.assertOk()
        val updatedDrug = json.decodeFromString(PharmacyDrugResponse.serializer(), stockResponse.bodyAsText())
        assertEquals(95, updatedDrug.quantity)

        val listResponse = client.get("/api/v1/clinics/$clinicId/pharmacy-transactions") { header(HttpHeaders.Authorization, auth) }
        listResponse.assertOk()
    }

    @Test
    fun `admin has full CRUD over pharmacy suppliers`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-suppliers") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacySupplierRequest.serializer(), PharmacySupplierRequest(name = "Acme Pharma", contactNumber = "0770 000 0000")))
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)
        val created = json.decodeFromString(PharmacySupplierResponse.serializer(), createResponse.bodyAsText())

        val updateResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-suppliers/${created.id}") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacySupplierRequest.serializer(), PharmacySupplierRequest(name = "Acme Pharma", contactNumber = "0790 111 1111")))
        }
        updateResponse.assertOk()
        val updated = json.decodeFromString(PharmacySupplierResponse.serializer(), updateResponse.bodyAsText())
        assertEquals("0790 111 1111", updated.contactNumber)

        client.get("/api/v1/clinics/$clinicId/pharmacy-suppliers") { header(HttpHeaders.Authorization, auth) }.assertOk()

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/pharmacy-suppliers/${created.id}") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `admin can manage form and drug categories independently by type`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        client.post("/api/v1/clinics/$clinicId/pharmacy-categories") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyCategoryRequest.serializer(), PharmacyCategoryRequest(type = "form", name = "Tablet")))
        }.let { assertEquals(HttpStatusCode.Created, it.status) }

        client.post("/api/v1/clinics/$clinicId/pharmacy-categories") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyCategoryRequest.serializer(), PharmacyCategoryRequest(type = "drug", name = "Analgesic")))
        }.let { assertEquals(HttpStatusCode.Created, it.status) }

        val formList = client.get("/api/v1/clinics/$clinicId/pharmacy-categories?type=form") { header(HttpHeaders.Authorization, auth) }
        formList.assertOk()
        val formCategories = json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(PharmacyCategoryResponse.serializer()), formList.bodyAsText())
        assertEquals(listOf("Tablet"), formCategories.map { it.name })

        val renameResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-categories/Tablet?type=form") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RenamePharmacyCategoryRequest.serializer(), RenamePharmacyCategoryRequest(name = "Capsule")))
        }
        renameResponse.assertOk()
        val renamed = json.decodeFromString(PharmacyCategoryResponse.serializer(), renameResponse.bodyAsText())
        assertEquals("Capsule", renamed.name)

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/pharmacy-categories/Analgesic?type=drug") {
            header(HttpHeaders.Authorization, auth)
        }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `admin can manage storage boxes`() = testApplication {
        installTestApp(dbFile)
        val token = client.loginAsAdmin()
        val auth = "Bearer ${token.accessToken}"
        val clinicId = token.user.clinicId

        val createResponse = client.post("/api/v1/clinics/$clinicId/pharmacy-boxes") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(PharmacyBoxRequest.serializer(), PharmacyBoxRequest(name = "Box A")))
        }
        assertEquals(HttpStatusCode.Created, createResponse.status)

        val renameResponse = client.put("/api/v1/clinics/$clinicId/pharmacy-boxes/Box%20A") {
            header(HttpHeaders.Authorization, auth)
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(RenamePharmacyBoxRequest.serializer(), RenamePharmacyBoxRequest(name = "Shelf 1")))
        }
        renameResponse.assertOk()
        val renamed = json.decodeFromString(PharmacyBoxResponse.serializer(), renameResponse.bodyAsText())
        assertEquals("Shelf 1", renamed.name)

        client.get("/api/v1/clinics/$clinicId/pharmacy-boxes") { header(HttpHeaders.Authorization, auth) }.assertOk()

        val deleteResponse = client.delete("/api/v1/clinics/$clinicId/pharmacy-boxes/Shelf%201") { header(HttpHeaders.Authorization, auth) }
        assertEquals(HttpStatusCode.NoContent, deleteResponse.status)
    }

    @Test
    fun `a user without pharmacy permission gets 403`() = testApplication {
        installTestApp(dbFile)
        val adminToken = client.loginAsAdmin()
        val clinicId = adminToken.user.clinicId

        client.post("/api/v1/clinics/$clinicId/users") {
            header(HttpHeaders.Authorization, "Bearer ${adminToken.accessToken}")
            contentType(ContentType.Application.Json)
            setBody(
                """{"username":"reception4","email":"reception4@clinic.local","password":"pw123456","defaultRole":"RECEPTION","permissions":["patients"]}""",
            )
        }
        val receptionLogin = client.post("/api/v1/auth/login") {
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(LoginRequest.serializer(), LoginRequest("reception4@clinic.local", "pw123456")))
        }
        val receptionToken = json.decodeFromString(TokenResponse.serializer(), receptionLogin.bodyAsText())

        val response = client.get("/api/v1/clinics/$clinicId/pharmacy-drugs") {
            header(HttpHeaders.Authorization, "Bearer ${receptionToken.accessToken}")
        }
        assertEquals(HttpStatusCode.Forbidden, response.status)
    }
}
