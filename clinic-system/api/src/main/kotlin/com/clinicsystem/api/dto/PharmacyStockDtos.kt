package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class PharmacyBatchResponse(
    val id: String,
    val drugId: String,
    val batchNumber: String?,
    val expiryDate: String?,
    val quantity: Int,
    val initialQuantity: Int,
    val purchasePrice: Double,
    val supplierId: String?,
    val invoiceNumber: String?,
    val receivedAt: String,
    val isExpired: Boolean,
)

@Serializable
data class PharmacyExpiringBatchResponse(
    val batch: PharmacyBatchResponse,
    val drugName: String,
)

@Serializable
data class PharmacyStockMovementResponse(
    val id: String,
    val drugId: String,
    val batchId: String?,
    val type: String,
    val quantityDelta: Int,
    val unitCost: Double?,
    val unitPrice: Double?,
    val reason: String?,
    val referenceId: String?,
    val userId: String?,
    val userName: String?,
    val createdAt: String,
)

@Serializable
data class PharmacyReceiptLineRequest(
    val drugId: String,
    val batchNumber: String? = null,
    val expiryDate: String? = null,
    val quantity: Int,
    val purchasePrice: Double = 0.0,
    val sellingPrice: Double? = null,
    val unitPrice: Double? = null,
)

@Serializable
data class PharmacyReceiptRequest(
    val items: List<PharmacyReceiptLineRequest>,
    val supplierId: String? = null,
    val invoiceNumber: String? = null,
    val date: String? = null,
    val id: String? = null,
    /** "credit" when bought on credit from the supplier ("آجل"); null or "cash" when paid. */
    val paymentMethod: String? = null,
)

@Serializable
data class PharmacySaleLineRequest(
    /** A drug id, or "adhoc-…" for an item not in the catalog (then name and unitPrice are required). */
    val drugId: String,
    val quantity: Int,
    val unitPrice: Double? = null,
    val name: String? = null,
    val itemType: String? = null,
    val unitCost: Double? = null,
    val barcode: String? = null,
)

@Serializable
data class PharmacySaleRequest(
    val items: List<PharmacySaleLineRequest>,
    val discount: Double = 0.0,
    val paymentMethod: String? = null,
    val customerName: String? = null,
    val patientId: String? = null,
    val prescriptionId: String? = null,
    val date: String? = null,
    /** Set by a client syncing a sale it already made while offline: sells even when the server
     * has less stock on record, and reports the difference in `shortfalls`. */
    val allowShortfall: Boolean = false,
    val id: String? = null,
    /** Customer account a credit sale is charged to. */
    val customerId: String? = null,
    /** Credit sale: the part paid at the counter. */
    val paidNow: Double = 0.0,
    /** Loyalty points spent on this sale; their value is already in [discount]. */
    val redeemPoints: Int = 0,
)

@Serializable
data class PharmacyReturnLineRequest(val drugId: String, val quantity: Int)

@Serializable
data class PharmacyReturnRequest(
    val saleId: String,
    val items: List<PharmacyReturnLineRequest>,
    val reason: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacyAllocationResponse(
    val drugId: String,
    val drugName: String,
    val batchId: String?,
    val batchNumber: String?,
    val expiryDate: String?,
    val quantity: Int,
    val unitPrice: Double,
    val unitCost: Double,
)

@Serializable
data class PharmacyStockOperationResponse(
    val transaction: PharmacyTransactionResponse,
    val allocations: List<PharmacyAllocationResponse>,
    val shortfalls: Map<String, Int>,
    val duplicate: Boolean,
    /** The drugs touched, with their new totals, so the client can update without a full reload. */
    val drugs: List<PharmacyDrugResponse>,
)

@Serializable
data class PharmacyBatchAdjustRequest(
    /** "adjust" (stock count correction) or "dispose" (expired / damaged). */
    val type: String,
    val newQuantity: Int,
    val reason: String,
)

@Serializable
data class PharmacyBatchUpdateRequest(
    val batchNumber: String? = null,
    val expiryDate: String? = null,
    val purchasePrice: Double? = null,
)

@Serializable
data class PharmacyBarcodeRequest(val barcode: String)

@Serializable
data class PharmacySalesSummaryResponse(
    val salesCount: Int,
    val salesTotal: Double,
    val discountTotal: Double,
    val costTotal: Double,
    val returnsCount: Int,
    val returnsTotal: Double,
    val netSales: Double,
    val grossProfit: Double,
    val purchasesTotal: Double,
    val disposedCost: Double,
)

@Serializable
data class PharmacyCustomerRequest(
    val name: String,
    val phone: String? = null,
    val notes: String? = null,
    val creditLimit: Double? = null,
    val id: String? = null,
)

@Serializable
data class PharmacyCustomerResponse(
    val id: String,
    val name: String,
    val phone: String?,
    val notes: String?,
    val creditLimit: Double?,
    val balance: Double,
    val lastActivity: String?,
    val createdAt: String,
    val points: Int = 0,
)

@Serializable
data class PharmacyCustomerPaymentRequest(
    val amount: Double,
    val note: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacyCustomerPaymentResponse(
    val id: String,
    val customerId: String,
    val amount: Double,
    val note: String?,
    val referenceId: String?,
    val userName: String?,
    val createdAt: String,
)

@Serializable
data class PharmacyStatementEntryResponse(
    val type: String,
    val id: String,
    val date: String,
    val amount: Double,
    val invoiceNumber: String?,
    val note: String?,
)

@Serializable
data class PharmacyCustomerStatementResponse(
    val customer: PharmacyCustomerResponse,
    val entries: List<PharmacyStatementEntryResponse>,
)

// ---------------------------------------------------------------- supplier accounts

@Serializable
data class PharmacySupplierBalanceResponse(
    val supplierId: String,
    val name: String,
    val phone: String?,
    val balance: Double,
    val creditPurchases: Double,
    val paid: Double,
    val lastActivity: String?,
)

@Serializable
data class PharmacySupplierPaymentRequest(
    val amount: Double,
    val method: String? = null,
    val note: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacySupplierPaymentResponse(
    val id: String,
    val supplierId: String,
    val amount: Double,
    val method: String,
    val note: String?,
    val userName: String?,
    val createdAt: String,
)

@Serializable
data class PharmacySupplierStatementResponse(
    val supplier: PharmacySupplierBalanceResponse,
    val entries: List<PharmacyStatementEntryResponse>,
)

// ---------------------------------------------------------------- cash shifts

@Serializable
data class PharmacyShiftOpenRequest(val openingCash: Double = 0.0, val id: String? = null)

@Serializable
data class PharmacyShiftCloseRequest(val countedCash: Double, val notes: String? = null)

@Serializable
data class PharmacyShiftSummaryResponse(
    val salesCount: Int,
    val cashSales: Double,
    val cardSales: Double,
    val creditSales: Double,
    val cashReturns: Double,
    val otherReturns: Double,
    val customerPayments: Double,
    val supplierPaymentsCash: Double,
    val cashPurchases: Double,
    val expectedCash: Double,
)

@Serializable
data class PharmacyShiftResponse(
    val id: String,
    val openedAt: String,
    val openedBy: String?,
    val openingCash: Double,
    val closedAt: String?,
    val closedBy: String?,
    val countedCash: Double?,
    val expectedCash: Double?,
    val difference: Double?,
    val notes: String?,
    val summary: PharmacyShiftSummaryResponse,
)

// ---------------------------------------------------------------- stock count, supplier returns, prices, settings

@Serializable
data class PharmacyCountLineRequest(val drugId: String, val counted: Int)

@Serializable
data class PharmacyCountRequest(val id: String, val lines: List<PharmacyCountLineRequest>, val note: String? = null)

@Serializable
data class PharmacyCountLineResponse(val drugId: String, val drugName: String, val before: Int, val after: Int, val difference: Int)

@Serializable
data class PharmacyCountResponse(val lines: List<PharmacyCountLineResponse>, val drugs: List<PharmacyDrugResponse>)

@Serializable
data class PharmacySupplierReturnLineRequest(val batchId: String, val quantity: Int)

@Serializable
data class PharmacySupplierReturnRequest(
    val supplierId: String,
    val items: List<PharmacySupplierReturnLineRequest>,
    val reason: String? = null,
    val id: String? = null,
)

@Serializable
data class PharmacyRepriceRequest(val drugIds: List<String>, val percent: Double, val roundTo: Int = 0)

@Serializable
data class PharmacyLoyaltyEntryResponse(val id: String, val points: Int, val referenceId: String?, val note: String?, val createdAt: String)
