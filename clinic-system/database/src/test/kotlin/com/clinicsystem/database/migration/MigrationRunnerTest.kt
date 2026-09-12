package com.clinicsystem.database.migration

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import java.nio.file.Files
import javax.sql.DataSource
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class MigrationRunnerTest {

    private lateinit var dbFile: java.io.File
    private lateinit var dataSource: DataSource

    @BeforeTest
    fun setUp() {
        dbFile = Files.createTempFile("clinicsystem-test", ".db").toFile()
        dbFile.delete()
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        dataSource = DataSourceFactory.create(config)
    }

    @AfterTest
    fun tearDown() {
        (dataSource as? AutoCloseable)?.close()
        dbFile.delete()
    }

    @Test
    fun `applies pending migrations and records them`() {
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all())

        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("SELECT value FROM schema_info WHERE key = 'schema_version'").use { rs ->
                    assertTrue(rs.next())
                    assertEquals("1", rs.getString("value"))
                }
                statement.executeQuery("SELECT COUNT(*) AS count FROM schema_migrations").use { rs ->
                    assertTrue(rs.next())
                    assertEquals(DatabaseMigrations.all().size, rs.getInt("count"))
                }
            }
        }
    }

    @Test
    fun `running twice does not reapply already-applied migrations`() {
        val runner = MigrationRunner(dataSource)
        runner.migrate(DatabaseMigrations.all())
        runner.migrate(DatabaseMigrations.all())

        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("SELECT COUNT(*) AS count FROM schema_migrations").use { rs ->
                    assertTrue(rs.next())
                    assertEquals(DatabaseMigrations.all().size, rs.getInt("count"))
                }
            }
        }
    }

    @Test
    fun `detects drift when an already-applied migration's content changes`() {
        val original = Migration(version = 1, name = "init_schema_info", sql = "CREATE TABLE schema_info (key TEXT PRIMARY KEY, value TEXT)")
        MigrationRunner(dataSource).migrate(listOf(original))

        val tampered = original.copy(sql = original.sql + "; -- someone edited this after it ran")

        val error = assertFailsWith<IllegalStateException> {
            MigrationRunner(dataSource).migrate(listOf(tampered))
        }
        assertTrue(error.message!!.contains("changed since it was applied"))
    }

    @Test
    fun `a semicolon inside a migration comment is not mistaken for a statement terminator`() {
        val migration = Migration(
            version = 1,
            name = "comment_semicolon",
            sql = "CREATE TABLE t (id TEXT PRIMARY KEY);\n-- a comment; with a semicolon in it\nINSERT INTO t (id) VALUES ('x');",
        )
        MigrationRunner(dataSource).migrate(listOf(migration))

        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("SELECT COUNT(*) AS count FROM t").use { rs ->
                    assertTrue(rs.next())
                    assertEquals(1, rs.getInt("count"))
                }
            }
        }
    }
}
