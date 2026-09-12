package com.tabhost.server.patients

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
import com.tabhost.server.database.migration.DatabaseMigrations
import com.tabhost.server.database.migration.MigrationRunner
import com.tabhost.server.identity.IdentityMigrations
import java.nio.file.Files
import org.jetbrains.exposed.v1.jdbc.Database

/** Spins up a throwaway SQLite file DB with every migration applied, for :patients tests. */
object PatientsTestSupport {
    fun freshDatabase(): Database {
        val dbFile = Files.createTempFile("tabhost-patients-test", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()

        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(
            DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all(),
        )

        return DatabaseFactory.connect(dataSource)
    }
}
