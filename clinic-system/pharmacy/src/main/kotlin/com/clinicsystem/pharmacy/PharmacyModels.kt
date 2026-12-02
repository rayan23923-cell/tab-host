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
    /** Storage path of an uploaded image (see [PharmacyDrugImageStorage]) — set only by
     * [PharmacyDrugImageService], never accepted directly from a create/update request. */
    val imagePath: String?,
    val imageContentType: String?,
    val supplierId: String?,
    val code: String?,
    val strength: String?,
    val usageAr: String?,
    val genericName: String? = null,
    /** How many sellable units (strips, ampoules...) make one pack. Stock quantities are in units. */
    val unitsPerPack: Int = 1,
    val unitName: String? = null,
    /** Price of one unit; null means sellingPrice / unitsPerPack. */
    val unitPrice: Double? = null,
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
    val discount: Double = 0.0,
    /** What the sold stock cost, from each batch's purchase price — for profit reports. */
    val costAmount: Double = 0.0,
    val paymentMethod: String? = null,
    val patientId: String? = null,
    val prescriptionId: String? = null,
    /** For a return: the sale it returns. */
    val referenceId: String? = null,
    val supplierId: String? = null,
    val invoiceNumber: String? = null,
    /** For a credit sale (and its returns): the customer account it is charged to. */
    val customerId: String? = null,
)

/** Matches the Flutter client's `PharmacySupplier` model. */
data class PharmacySupplier(
    val id: String,
    val clinicId: String,
    val name: String,
    val contactNumber: String?,
    val email: String?,
    val address: String?,
    val notes: String?,
)

/**
 * A named reference-list entry. The client keeps two separate plain string lists
 * (`PharmacyProvider._formCategories` and `_drugCategories`), but its own local SQLite cache
 * already unifies both into one `pharmacy_categories` table distinguished by a `type` column
 * ('form' or 'drug') — this mirrors that shape exactly rather than inventing a new one.
 * [name] is the natural key (a `PharmacyDrug.category`/`formCategory` field references it by
 * name, never by id), scoped per clinic + type since two clinics' category lists must stay
 * independent even though the client's old Firestore collections were global.
 */
data class PharmacyCategory(
    val clinicId: String,
    val type: String,
    val name: String,
)

/** A named storage location (`PharmacyProvider._boxes`, referenced by `PharmacyDrug.box`).
 * [name] is the natural key, scoped per clinic — same reasoning as [PharmacyCategory]. */
data class PharmacyBox(
    val clinicId: String,
    val name: String,
)
