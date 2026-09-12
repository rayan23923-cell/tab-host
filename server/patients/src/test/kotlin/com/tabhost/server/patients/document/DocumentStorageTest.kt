package com.tabhost.server.patients.document

import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertNull

class DocumentStorageTest {

    @Test
    fun `saves and reads bytes back by id`() {
        val root = Files.createTempDirectory("tabhost-docs-test").toFile()
        val storage = DocumentStorage(root.absolutePath)

        val path = storage.save("doc1", "hello".toByteArray())
        val readBack = storage.read(path)

        assertContentEquals("hello".toByteArray(), readBack)
    }

    @Test
    fun `refuses to read a path outside its own root`() {
        val root = Files.createTempDirectory("tabhost-docs-test").toFile()
        val storage = DocumentStorage(root.absolutePath)
        val outsideFile = Files.createTempFile("outside", ".txt").toFile().apply { writeText("secret") }

        assertNull(storage.read(outsideFile.absolutePath))
    }
}
