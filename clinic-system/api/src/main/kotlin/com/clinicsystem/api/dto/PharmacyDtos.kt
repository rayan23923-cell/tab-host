package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement

@Serializable
data class PharmacyDrugRequest(
    val name: String,
    val category: String = "Other",
    val formCategory: String = "Other",
    val batchNumber: String? = null,
    val expirationDate: String? = null,
    val quantity: Int = 0,
    val purchasePrice: Double = 0.0,
    val sellingPrice: Double = 0.0,
    val barcode: String? = null,
    val manufacturer: String? = null,
    val box: String? = null,
    val boxPosition: String? = null,
    val lowStockThreshold: Int = 10,
    val supplierId: String? = null,
    val code: String? = null,
    val strength: String? = null,
    val usageAr: String? = null,
    val id: String? = null,
    val genericName: String? = null,
    val unitsPerPack: Int = 1,
    val unitName: String? = null,
    val unitPrice: Double? = null,
)

@Serializable
data class PharmacyDrugResponse(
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
    val genericName: String? = null,
    val unitsPerPack: Int = 1,
    val unitName: String? = null,
    val unitPrice: Double? = null,
)

/** [items] is a free-form JSON array: the client's own `TransactionItem` list, round-tripped
 * as one opaque blob — the server never queries into it, same reasoning as `Patient.clinicalData`. */
@Serializable
data class PharmacyTransactionRequest(
    val type: String,
    val items: JsonElement = JsonArray(emptyList()),
    val totalAmount: Double,
    val date: String,
    val customerName: String? = null,
    val handledBy: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacyTransactionResponse(
    val id: String,
    val clinicId: String,
    val type: String,
    val items: JsonElement,
    val totalAmount: Double,
    val date: String,
    val customerName: String?,
    val handledBy: String?,
    val createdAt: String,
    val discount: Double = 0.0,
    val costAmount: Double = 0.0,
    val paymentMethod: String? = null,
    val patientId: String? = null,
    val prescriptionId: String? = null,
    val referenceId: String? = null,
    val supplierId: String? = null,
    val invoiceNumber: String? = null,
    val customerId: String? = null,
)

@Serializable
data class PharmacySupplierRequest(
    val name: String,
    val contactNumber: String? = null,
    val email: String? = null,
    val address: String? = null,
    val notes: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacySupplierResponse(
    val id: String,
    val clinicId: String,
    val name: String,
    val contactNumber: String?,
    val email: String?,
    val address: String?,
    val notes: String?,
)

@Serializable
data class PharmacyCategoryRequest(
    val type: String,
    val name: String,
)

@Serializable
data class RenamePharmacyCategoryRequest(
    val name: String,
)

@Serializable
data class PharmacyCategoryResponse(
    val clinicId: String,
    val type: String,
    val name: String,
)

@Serializable
data class PharmacyBoxRequest(
    val name: String,
)

@Serializable
data class RenamePharmacyBoxRequest(
    val name: String,
)

@Serializable
data class PharmacyBoxResponse(
    val clinicId: String,
    val name: String,
)
