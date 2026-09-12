package com.clinicsystem.laboratory

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import com.clinicsystem.identity.IdentityMigrations
import java.nio.file.Files
import org.jetbrains.exposed.v1.jdbc.Database

object LaboratoryTestSupport {
    fun freshDatabase(): Database {
        val dbFile = Files.createTempFile("clinicsystem-laboratory-test", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(
            DatabaseMigrations.all() + IdentityMigrations.all() + LaboratoryMigrations.all(),
        )
        return DatabaseFactory.connect(dataSource)
    }
}
