package com.clinicsystem.pharmacy

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object PharmacyMigrations {
    private val entries = listOf(
        MigrationEntry(version = 10, name = "pharmacy", fileName = "V10__pharmacy.sql"),
        MigrationEntry(version = 14, name = "pharmacy_reference_data", fileName = "V14__pharmacy_reference_data.sql"),
        MigrationEntry(version = 18, name = "pharmacy_drug_image", fileName = "V18__pharmacy_drug_image.sql"),
        MigrationEntry(version = 25, name = "pharmacy_stock", fileName = "V25__pharmacy_stock.sql"),
        MigrationEntry(version = 26, name = "pharmacy_customers", fileName = "V26__pharmacy_customers.sql"),
        MigrationEntry(version = 27, name = "pharmacy_supplier_accounts_shifts", fileName = "V27__pharmacy_supplier_accounts_shifts.sql"),
        MigrationEntry(version = 28, name = "pharmacy_settings_loyalty", fileName = "V28__pharmacy_settings_loyalty.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
