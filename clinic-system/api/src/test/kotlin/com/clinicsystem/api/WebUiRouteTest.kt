package com.clinicsystem.api

import com.clinicsystem.api.TestSupport.installTestApp
import com.clinicsystem.api.routes.ClasspathWebUiSource
import com.clinicsystem.api.routes.DirectoryWebUiSource
import com.clinicsystem.api.routes.normalizeWebPath
import com.clinicsystem.api.routes.resolveWebUiSource
import io.ktor.client.request.get
import io.ktor.client.request.head
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.testApplication
import java.io.File
import java.net.URLClassLoader
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class WebUiRouteTest {

    private lateinit var dbFile: File
    private lateinit var webDir: File

    @BeforeTest
    fun setUp() {
        dbFile = TestSupport.newTempDbFile()
        webDir = Files.createTempDirectory("clinicsystem-webui-test").toFile()
        File(webDir, "index.html").writeText("<html>azo web</html>")
        File(webDir, "main.dart.js").writeText("console.log('azo')")
        File(webDir, "canvaskit").mkdirs()
        File(webDir, "canvaskit/canvaskit.wasm").writeBytes(byteArrayOf(0, 0x61, 0x73, 0x6d))
        // A file outside the web root that traversal attempts would try to reach.
        File(webDir.parentFile, "secret-${webDir.name}.txt").writeText("secret")
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
        File(webDir.parentFile, "secret-${webDir.name}.txt").delete()
        webDir.deleteRecursively()
    }

    @Test
    fun `serves index html at the root and files with the right types`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("WEB_UI_PATH" to webDir.absolutePath))

        val root = client.get("/")
        assertEquals(HttpStatusCode.OK, root.status)
        assertEquals("<html>azo web</html>", root.bodyAsText())
        assertTrue(root.headers[HttpHeaders.ContentType]!!.startsWith("text/html"))
        assertEquals("no-cache", root.headers[HttpHeaders.CacheControl])

        val js = client.get("/main.dart.js")
        assertEquals(HttpStatusCode.OK, js.status)
        assertTrue(js.headers[HttpHeaders.ContentType]!!.startsWith("text/javascript"))

        val wasm = client.get("/canvaskit/canvaskit.wasm")
        assertEquals(HttpStatusCode.OK, wasm.status)
        assertEquals("application/wasm", wasm.headers[HttpHeaders.ContentType])

        val head = client.head("/main.dart.js")
        assertEquals(HttpStatusCode.OK, head.status)
    }

    @Test
    fun `answers 304 when the browser already has the current build`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("WEB_UI_PATH" to webDir.absolutePath))

        val first = client.get("/main.dart.js")
        val etag = assertNotNull(first.headers[HttpHeaders.ETag])
        val second = client.get("/main.dart.js") { header(HttpHeaders.IfNoneMatch, etag) }
        assertEquals(HttpStatusCode.NotModified, second.status)
    }

    @Test
    fun `api routes still win and unknown api paths stay JSON 404s`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("WEB_UI_PATH" to webDir.absolutePath))

        assertEquals(HttpStatusCode.OK, client.get("/health").status)
        assertEquals(HttpStatusCode.OK, client.get("/api/v1/ping").status)

        val missingApi = client.get("/api/v1/does-not-exist")
        assertEquals(HttpStatusCode.NotFound, missingApi.status)
        assertTrue(!missingApi.bodyAsText().contains("azo web"))

        assertEquals(HttpStatusCode.NotFound, client.get("/nope.js").status)
    }

    @Test
    fun `never serves files outside the web folder`() = testApplication {
        installTestApp(dbFile, extraEnv = mapOf("WEB_UI_PATH" to webDir.absolutePath))

        val secret = "secret-${webDir.name}.txt"
        for (attempt in listOf("/../$secret", "/%2e%2e/$secret", "/canvaskit/..%2F..%2F$secret")) {
            val response = client.get(attempt)
            assertTrue(!response.bodyAsText().contains("secret"), "leaked via $attempt")
        }
    }

    @Test
    fun `picks the folder first, then a bundled build, else nothing`() {
        // A class loader that sees nothing, standing in for a server built without the web UI.
        val nothingBundled = ClasspathWebUiSource(classLoader = URLClassLoader(arrayOf(), null))
        assertNull(resolveWebUiSource(null, nothingBundled))
        assertNull(resolveWebUiSource("/does/not/exist", nothingBundled))
        assertTrue(resolveWebUiSource(webDir.absolutePath, nothingBundled) is DirectoryWebUiSource)

        // A class loader whose classpath root holds webui/index.html, like the packaged server.
        val classpathRoot = Files.createTempDirectory("clinicsystem-webui-cp").toFile()
        try {
            File(classpathRoot, "webui").mkdirs()
            File(classpathRoot, "webui/index.html").writeText("<html>bundled</html>")
            val loader = URLClassLoader(arrayOf(classpathRoot.toURI().toURL()), null)
            val source = resolveWebUiSource(null, ClasspathWebUiSource(classLoader = loader))
            assertTrue(source is ClasspathWebUiSource)
            assertEquals("<html>bundled</html>", source.open("index.html")!!.use { String(it.readBytes()) })
            assertNull(source.open("missing.js"))
        } finally {
            classpathRoot.deleteRecursively()
        }
    }

    @Test
    fun `normalizes request paths`() {
        assertEquals("index.html", normalizeWebPath("/"))
        assertEquals("index.html", normalizeWebPath(""))
        assertEquals("assets/index.html", normalizeWebPath("/assets/"))
        assertEquals("a/b.js", normalizeWebPath("/a/./b.js"))
        assertNull(normalizeWebPath("/a/../../etc/passwd"))
        assertNull(normalizeWebPath("/a\\..\\b"))
    }
}
