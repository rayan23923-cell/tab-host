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
