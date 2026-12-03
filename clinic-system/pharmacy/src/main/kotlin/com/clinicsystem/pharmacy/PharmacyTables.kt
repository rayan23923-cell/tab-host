package com.clinicsystem.pharmacy

import org.jetbrains.exposed.v1.core.Table

object PharmacyDrugsTable : Table("pharmacy_drugs") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val category = varchar("category", 128).default("Other")
    val formCategory = varchar("form_category", 128).default("Other")
    val batchNumber = varchar("batch_number", 128).nullable()
    val expirationDate = varchar("expiration_date", 64).nullable()
    val quantity = integer("quantity").default(0)
    val purchasePrice = double("purchase_price").default(0.0)
    val sellingPrice = double("selling_price").default(0.0)
    val barcode = varchar("barcode", 128).nullable()
    val manufacturer = varchar("manufacturer", 255).nullable()
    val box = varchar("box", 128).nullable()
    val boxPosition = varchar("box_position", 64).nullable()
    val lowStockThreshold = integer("low_stock_threshold").default(10)
    val imagePath = varchar("image_path", 500).nullable()
    val imageContentType = varchar("image_content_type", 128).nullable()
    val supplierId = varchar("supplier_id", 36).nullable()
    val code = varchar("code", 128).nullable()
    val strength = varchar("strength", 128).nullable()
    val usageAr = text("usage_ar").nullable()
    val genericName = varchar("generic_name", 255).nullable()
    val unitsPerPack = integer("units_per_pack").default(1)
    val unitName = varchar("unit_name", 64).nullable()
    val unitPrice = double("unit_price").nullable()

    override val primaryKey = PrimaryKey(id)
}

object PharmacyTransactionsTable : Table("pharmacy_transactions") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val type = varchar("type", 16)
    val itemsJson = text("items_json").default("[]")
    val totalAmount = double("total_amount").default(0.0)
    val date = varchar("date", 64)
    val customerName = varchar("customer_name", 255).nullable()
    val handledBy = varchar("handled_by", 255).nullable()
    val createdAt = varchar("created_at", 64)
    val discount = double("discount").default(0.0)
    val costAmount = double("cost_amount").default(0.0)
    val paymentMethod = varchar("payment_method", 32).nullable()
    val patientId = varchar("patient_id", 36).nullable()
    val prescriptionId = varchar("prescription_id", 64).nullable()
    val referenceId = varchar("reference_id", 64).nullable()
    val supplierId = varchar("supplier_id", 36).nullable()
    val invoiceNumber = varchar("invoice_number", 128).nullable()
    val customerId = varchar("customer_id", 36).nullable()

    override val primaryKey = PrimaryKey(id)
}

object PharmacySuppliersTable : Table("pharmacy_suppliers") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val contactNumber = varchar("contact_number", 64).nullable()
    val email = varchar("email", 255).nullable()
    val address = varchar("address", 500).nullable()
    val notes = text("notes").nullable()

    override val primaryKey = PrimaryKey(id)
}

/** [name] is part of the primary key, not [id] — see [PharmacyCategory]'s KDoc. */
object PharmacyCategoriesTable : Table("pharmacy_categories") {
    val clinicId = varchar("clinic_id", 36)
    val type = varchar("type", 16)
    val name = varchar("name", 128)

    override val primaryKey = PrimaryKey(clinicId, type, name)
}

/** [name] is part of the primary key, not [id] — see [PharmacyBox]'s KDoc. */
object PharmacyBoxesTable : Table("pharmacy_boxes") {
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 128)

    override val primaryKey = PrimaryKey(clinicId, name)
}

object PharmacyBatchesTable : Table("pharmacy_batches") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val drugId = varchar("drug_id", 36)
    val batchNumber = varchar("batch_number", 128).nullable()
    val expiryDate = varchar("expiry_date", 32).nullable()
    val quantity = integer("quantity").default(0)
    val initialQuantity = integer("initial_quantity").default(0)
    val purchasePrice = double("purchase_price").default(0.0)
    val supplierId = varchar("supplier_id", 36).nullable()
    val invoiceNumber = varchar("invoice_number", 128).nullable()
    val receivedAt = varchar("received_at", 64)
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object PharmacyStockMovementsTable : Table("pharmacy_stock_movements") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val drugId = varchar("drug_id", 64) // 64: an item sold outside the catalog is "adhoc-" + a UUID (42)
    val batchId = varchar("batch_id", 64).nullable()
    val type = varchar("type", 16)
    val quantityDelta = integer("quantity_delta")
    val unitCost = double("unit_cost").nullable()
    val unitPrice = double("unit_price").nullable()
    val reason = text("reason").nullable()
    val referenceId = varchar("reference_id", 64).nullable()
    val userId = varchar("user_id", 36).nullable()
    val userName = varchar("user_name", 255).nullable()
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object PharmacyDrugBarcodesTable : Table("pharmacy_drug_barcodes") {
    val clinicId = varchar("clinic_id", 36)
    val barcode = varchar("barcode", 128)
    val drugId = varchar("drug_id", 36)

    override val primaryKey = PrimaryKey(clinicId, barcode)
}

object PharmacyCustomersTable : Table("pharmacy_customers") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val phone = varchar("phone", 64).nullable()
    val notes = text("notes").nullable()
    val creditLimit = double("credit_limit").nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object PharmacyCustomerPaymentsTable : Table("pharmacy_customer_payments") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val customerId = varchar("customer_id", 36)
    val amount = double("amount")
    val note = text("note").nullable()
    val referenceId = varchar("reference_id", 64).nullable()
    val userName = varchar("user_name", 255).nullable()
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object PharmacyCountersTable : Table("pharmacy_counters") {
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 64)
    val value = integer("value").default(0)

    override val primaryKey = PrimaryKey(clinicId, name)
}

object PharmacySupplierPaymentsTable : Table("pharmacy_supplier_payments") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val supplierId = varchar("supplier_id", 36)
    val amount = double("amount")
    val method = varchar("method", 16).default("cash")
    val note = text("note").nullable()
    val userName = varchar("user_name", 255).nullable()
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object PharmacyShiftsTable : Table("pharmacy_shifts") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val openedAt = varchar("opened_at", 64)
    val openedBy = varchar("opened_by", 255).nullable()
    val openingCash = double("opening_cash").default(0.0)
    val closedAt = varchar("closed_at", 64).nullable()
    val closedBy = varchar("closed_by", 255).nullable()
    val countedCash = double("counted_cash").nullable()
    val expectedCash = double("expected_cash").nullable()
    val summary = text("summary").nullable()
    val notes = text("notes").nullable()

    override val primaryKey = PrimaryKey(id)
}

object PharmacySettingsTable : Table("pharmacy_settings") {
    val clinicId = varchar("clinic_id", 36)
    val key = varchar("key", 64)
    val value = text("value")
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(clinicId, key)
}

object PharmacyLoyaltyEntriesTable : Table("pharmacy_loyalty_entries") {
    val id = varchar("id", 64)
    val clinicId = varchar("clinic_id", 36)
    val customerId = varchar("customer_id", 36)
    val points = integer("points")
    val referenceId = varchar("reference_id", 64).nullable()
    val note = text("note").nullable()
    val createdAt = varchar("created_at", 64)

    override val primaryKey = PrimaryKey(id)
}
