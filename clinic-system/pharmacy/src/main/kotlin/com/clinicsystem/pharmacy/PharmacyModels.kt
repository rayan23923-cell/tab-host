package com.clinicsystem.pharmacy

/** Matches the Flutter client's `PharmacyDrug` model — one catalog/inventory item. */
data class PharmacyDrug(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val formCategory: String,
    val batchNumber: String?,
    val expirationDate: String?,
    val quantity: Int,
    val purchasePrice: Double,
    val sellingPrice: Double,
    val barcode: String?,
    val manufacturer: String?,
    val box: String?,
    val boxPosition: String?,
    val lowStockThreshold: Int,
    val imagePath: String?,
    val supplierId: String?,
    val code: String?,
    val strength: String?,
    val usageAr: String?,
)

/** Matches the Flutter client's `PharmacyTransaction` model (a sale or a purchase).
 * [itemsJson] is a JSON array of the client's `TransactionItem` objects — round-tripped as one
 * opaque blob, same reasoning as `Patient.clinicalDataJson`: line items are never queried
 * individually on the server, only the transaction total and type are. */
data class PharmacyTransaction(
    val id: String,
    val clinicId: String,
    val type: String,
    val itemsJson: String,
    val totalAmount: Double,
    val date: String,
    val customerName: String?,
    val handledBy: String?,
    val createdAt: String,
)
