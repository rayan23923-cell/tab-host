package com.clinicsystem.pharmacy

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import com.clinicsystem.identity.IdentityMigrations
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

class PharmacyStockMigrationTest {

    @Test
    fun `existing drugs keep their stock as one opening batch`() = runTest {
        val dbFile = Files.createTempFile("clinicsystem-pharmacy-migration", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        val base = DatabaseMigrations.all() + IdentityMigrations.all()
        val pharmacy = PharmacyMigrations.all()
        MigrationRunner(dataSource).migrate(base + pharmacy.filter { it.version < 25 })
        dataSource.connection.use { c ->
            c.createStatement().use {
                it.execute(
                    "INSERT INTO pharmacy_drugs (id, clinic_id, name, batch_number, expiration_date, quantity, purchase_price, barcode) " +
                        "VALUES ('d1', 'c1', 'Panadol', 'P-9', '2028-03-10T00:00:00.000', 37, 1.5, '111'), " +
                        "('d2', 'c1', 'Empty', NULL, NULL, 0, 0, NULL)",
                )
            }
        }
        MigrationRunner(dataSource).migrate(base + pharmacy)
        val stock = PharmacyStockService(DatabaseFactory.connect(dataSource))
        val batch = stock.listBatches("c1", "d1").single()
        assertEquals(37, batch.quantity)
        assertEquals("2028-03-10", batch.expiryDate)
        assertEquals("P-9", batch.batchNumber)
        assertEquals(1.5, batch.purchasePrice)
        assertEquals(0, stock.listBatches("c1", "d2", includeEmpty = true).size)
        assertEquals("d1", stock.findDrugByBarcode("c1", "111")?.id)
        assertEquals("opening", stock.listMovements("c1", "d1").single().type)
    }
}
