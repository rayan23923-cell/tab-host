package com.clinicsystem.appointments

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object AppointmentMigrations {
    private val entries = listOf(
        MigrationEntry(version = 20, name = "appointments", fileName = "V20__appointments.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
