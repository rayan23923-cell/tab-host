package com.tabhost.server.identity

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
import com.tabhost.server.database.migration.DatabaseMigrations
import com.tabhost.server.database.migration.MigrationRunner
import java.io.File
import java.nio.file.Files
import javax.sql.DataSource
import org.jetbrains.exposed.v1.jdbc.Database

/** Spins up a throwaway SQLite file DB with every migration applied, for repository tests. */
object IdentityTestSupport {
    fun freshDatabase(): Pair<Database, DataSource> {
        val dbFile: File = Files.createTempFile("tabhost-identity-test", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()

        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all())

        return DatabaseFactory.connect(dataSource) to dataSource
    }
}
