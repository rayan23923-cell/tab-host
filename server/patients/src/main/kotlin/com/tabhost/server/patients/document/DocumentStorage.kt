package com.tabhost.server.patients.document

import java.io.File

/** Writes/reads document bytes under a configured root directory. Filenames on disk are the
 * document's own id — never the user-supplied file name — so nothing resembling a path
 * (`../../etc/passwd`) from a client ever reaches the filesystem. */
class DocumentStorage(rootPath: String) {
    private val root = File(rootPath).also { it.mkdirs() }

    fun save(documentId: String, bytes: ByteArray): String {
        val file = File(root, documentId)
        file.writeBytes(bytes)
        return file.absolutePath
    }

    fun read(storagePath: String): ByteArray? {
        val file = File(storagePath)
        if (!file.exists() || file.parentFile?.canonicalFile != root.canonicalFile) return null
        return file.readBytes()
    }
}
