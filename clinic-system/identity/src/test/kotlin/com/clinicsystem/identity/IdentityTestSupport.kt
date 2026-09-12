package com.clinicsystem.identity

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import java.io.File
import java.nio.file.Files
import javax.sql.DataSource
import org.jetbrains.exposed.v1.jdbc.Database

/** Spins up a throwaway SQLite file DB with every migration applied, for repository tests. */
object IdentityTestSupport {
    fun freshDatabase(): Pair<Database, DataSource> {
        val dbFile: File = Files.createTempFile("clinicsystem-identity-test", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()

        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all())

        return DatabaseFactory.connect(dataSource) to dataSource
    }
}
