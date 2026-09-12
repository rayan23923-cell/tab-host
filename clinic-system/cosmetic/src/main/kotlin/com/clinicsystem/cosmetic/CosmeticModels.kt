package com.clinicsystem.cosmetic

/**
 * Matches the Flutter client's `CosmeticSession` class hierarchy (`LaserSession`,
 * `BotoxSession`, `FillerSession`, `SkinCareSession` — [type] is the discriminator).
 * Only the fields shared by every subtype and actually used for filtering/computation
 * server-side-adjacent logic (doctor commissions by date range, filler consumption by date)
 * are typed columns; everything that varies per subtype (laser's machine/fluence/wavelength,
 * botox's brand/areas, filler's volume/batch, skin-care's treatmentType/cocktail, plus every
 * subtype's `visits` list and before/after image paths) lives in one opaque [detailsJson]
 * blob — the server never queries into it, same reasoning as `Patient.clinicalDataJson`.
 */
data class CosmeticSession(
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
    val detailsJson: String,
    val createdAt: String,
    val updatedAt: String,
)

/** Matches the Flutter client's `CosmeticPackage` model — a prepaid bundle of sessions. */
data class CosmeticPackage(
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

/** Matches the Flutter client's `CosmeticCatalogService` model — a priced service offering. */
data class CosmeticCatalogService(
    val id: String,
    val clinicId: String,
    val name: String,
    val type: String,
    val price: Double,
    val cost: Double,
    val doctorPercentage: Double,
)

/**
 * One row per clinic. Matches the single Firestore document the client used to read/write at
 * `settings/cosmetic_settings_{clinicId}` — [exchangeRate] is typed since the client already
 * treats it as a standalone number in several places; everything else (laser machine settings,
 * botox/filler brand lists, skin-care treatment/serum lists) is config data the server never
 * interprets, kept as one opaque [detailsJson] blob.
 */
data class CosmeticSettings(
    val clinicId: String,
    val exchangeRate: Double,
    val detailsJson: String,
)
