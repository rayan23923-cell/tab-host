package com.tabhost.server.database

import com.tabhost.server.core.config.AppConfig
import java.io.File
import java.nio.file.Files
import javax.sql.DataSource
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class DataSourceFactoryTest {

    private lateinit var dbFile: java.io.File
    private lateinit var dataSource: DataSource

    @BeforeTest
    fun setUp() {
        dbFile = Files.createTempFile("tabhost-pragma-test", ".db").toFile()
        dbFile.delete()
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        dataSource = DataSourceFactory.create(config)
    }

    @AfterTest
    fun tearDown() {
        (dataSource as? AutoCloseable)?.close()
        dbFile.delete()
        File(dbFile.absolutePath + "-wal").delete()
        File(dbFile.absolutePath + "-shm").delete()
    }

    @Test
    fun `foreign key enforcement is actually on`() {
        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("PRAGMA foreign_keys").use { rs ->
                    assertTrue(rs.next())
                    assertEquals(1, rs.getInt(1))
                }
            }
        }
    }

    @Test
    fun `journal mode is WAL`() {
        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("PRAGMA journal_mode").use { rs ->
                    assertTrue(rs.next())
                    assertEquals("wal", rs.getString(1).lowercase())
                }
            }
        }
    }

    @Test
    fun `busy timeout is configured`() {
        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("PRAGMA busy_timeout").use { rs ->
                    assertTrue(rs.next())
                    assertEquals(5000, rs.getInt(1))
                }
            }
        }
    }

    @Test
    fun `foreign key violation is actually rejected`() {
        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.execute("CREATE TABLE parent (id TEXT PRIMARY KEY)")
                statement.execute("CREATE TABLE child (id TEXT PRIMARY KEY, parent_id TEXT REFERENCES parent(id))")
            }
            val threw = runCatching {
                connection.createStatement().use { statement ->
                    statement.execute("INSERT INTO child (id, parent_id) VALUES ('c1', 'does-not-exist')")
                }
            }.isFailure
            assertTrue(threw, "inserting a child row with a non-existent parent id should fail with foreign_keys=on")
        }
    }
}
