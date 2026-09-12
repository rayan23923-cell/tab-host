package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** [details] holds everything specific to the session's [type] (laser machine/fluence/wavelength,
 * botox brand/areas, filler volume/batch, skin-care treatmentType/cocktail), its `visits` list,
 * and before/after image paths — never queried individually on the server, same reasoning as
 * `Patient.clinicalData`. */
@Serializable
data class CosmeticSessionRequest(
    val patientId: String,
    val patientName: String,
    val date: String,
    val priceIQD: Double = 0.0,
    val priceUSD: Double = 0.0,
    val paidIQD: Double = 0.0,
    val paidUSD: Double = 0.0,
    val doctorId: String,
    val notes: String? = null,
    val type: String,
    val details: JsonElement = JsonObject(emptyMap()),
    val id: String? = null,
)

@Serializable
data class CosmeticSessionResponse(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val patientName: String,
    val date: String,
    val priceIQD: Double,
    val priceUSD: Double,
    val paidIQD: Double,
    val paidUSD: Double,
    val doctorId: String,
    val notes: String?,
    val type: String,
    val details: JsonElement,
    val createdAt: String,
    val updatedAt: String,
)

@Serializable
data class CosmeticPackageRequest(
    val patientId: String,
    val name: String,
    val type: String,
    val totalSessions: Int,
    val usedSessions: Int = 0,
    val totalPriceIQD: Double = 0.0,
    val totalPriceUSD: Double = 0.0,
    val purchaseDate: String,
    val id: String? = null,
)

@Serializable
data class CosmeticPackageResponse(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val name: String,
    val type: String,
    val totalSessions: Int,
    val usedSessions: Int,
    val totalPriceIQD: Double,
    val totalPriceUSD: Double,
    val purchaseDate: String,
)

@Serializable
data class CosmeticCatalogServiceRequest(
    val name: String,
    val type: String,
    val price: Double = 0.0,
    val cost: Double = 0.0,
    val doctorPercentage: Double = 0.0,
    val id: String? = null,
)

@Serializable
data class CosmeticCatalogServiceResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val type: String,
    val price: Double,
    val cost: Double,
    val doctorPercentage: Double,
)

/** [details] holds laser machine settings and botox/filler/skin-care brand and treatment name
 * lists — one row per clinic, configuration the server never interprets. */
@Serializable
data class CosmeticSettingsRequest(
    val exchangeRate: Double = 1500.0,
    val details: JsonElement = JsonObject(emptyMap()),
)

@Serializable
data class CosmeticSettingsResponse(
    val clinicId: String,
    val exchangeRate: Double,
    val details: JsonElement,
)
