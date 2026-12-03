package com.clinicsystem.api.routes

import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.content.OutgoingContent
import io.ktor.http.decodeURLPart
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.header
import io.ktor.server.request.path
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.head
import io.ktor.utils.io.jvm.javaio.toByteReadChannel
import java.io.File
import java.io.InputStream
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("WebUi")

/**
 * Where the browser version of clinic-app (a `flutter build web` output) is read from. The
 * server only needs "open this relative path", so a host can back it with whatever storage it
 * has: a folder on disk, the server's own classpath, or (later, if ever needed) Android assets.
 */
interface WebUiSource {
    /** A stable token that changes whenever any file might have changed; used as an ETag. */
    val version: String

    /** Opens [path] (already normalized, no leading slash, never containing `..`), or null. */
    fun open(path: String): InputStream?

    /** Size in bytes of [path] when known up front, so the response can carry Content-Length. */
    fun size(path: String): Long? = null
}

/** Serves a folder on disk, e.g. `WEB_UI_PATH=/opt/clinic/web`. */
class DirectoryWebUiSource(private val root: File) : WebUiSource {
    private val canonicalRoot = root.canonicalFile

    override val version: String
        get() = File(canonicalRoot, "index.html").lastModified().toString(16)

    override fun open(path: String): InputStream? = resolve(path)?.inputStream()

    override fun size(path: String): Long? = resolve(path)?.length()

    private fun resolve(path: String): File? {
        val file = File(canonicalRoot, path).canonicalFile
        // Belt and braces on top of normalizeWebPath(): never serve anything outside the root,
        // even through a symlink inside it.
        if (!file.path.startsWith(canonicalRoot.path + File.separator)) return null
        return file.takeIf { it.isFile }
    }
}

/**
 * Serves a web build packaged inside the server itself under `webui/` on the classpath: that is
 * how it reaches the Android tablet host (the api jar's resources end up in the APK) and the
 * desktop host's jar with no extra install step. Contents can't change while the process runs,
 * so the start time is a valid version.
 */
class ClasspathWebUiSource(
    private val classLoader: ClassLoader = WebUiSource::class.java.classLoader,
    private val prefix: String = "webui",
) : WebUiSource {
    override val version: String = System.currentTimeMillis().toString(16)

    override fun open(path: String): InputStream? = classLoader.getResourceAsStream("$prefix/$path")

    fun isPresent(): Boolean = classLoader.getResource("$prefix/index.html") != null
}

/**
 * Picks the web build to serve: [webUiPath] if it names a folder with an index.html, otherwise
 * one bundled on the classpath, otherwise none (the server then behaves exactly as before:
 * API only, 404 at `/`).
 */
fun resolveWebUiSource(
    webUiPath: String?,
    bundled: ClasspathWebUiSource = ClasspathWebUiSource(),
): WebUiSource? {
    if (webUiPath != null) {
        val dir = File(webUiPath)
        if (File(dir, "index.html").isFile) {
            logger.info("WEB_UI serving folder {}", dir.absolutePath)
            return DirectoryWebUiSource(dir)
        }
        logger.warn("WEB_UI_PATH={} has no index.html; ignoring it", dir.absolutePath)
    }
    if (bundled.isPresent()) {
        logger.info("WEB_UI serving the build bundled with the server")
        return bundled
    }
    logger.info("WEB_UI not available (no web build bundled and WEB_UI_PATH not set)")
    return null
}

/**
 * Returns the cleaned relative path for a request path, or null if it tries to climb out of the
 * web root. An empty path or a trailing slash means that folder's index.html.
 */
internal fun normalizeWebPath(requestPath: String): String? {
    val segments = requestPath.split('/').filter { it.isNotEmpty() && it != "." }
    if (segments.any { it == ".." || it.contains('\\') || it.contains('\u0000') }) return null
    val joined = segments.joinToString("/")
    return when {
        joined.isEmpty() -> "index.html"
        requestPath.endsWith("/") -> "$joined/index.html"
        else -> joined
    }
}

internal fun contentTypeForWebPath(path: String): ContentType = when (path.substringAfterLast('.', "").lowercase()) {
    "html", "htm" -> ContentType.Text.Html.withParameter("charset", "utf-8")
    "js", "mjs" -> ContentType("text", "javascript").withParameter("charset", "utf-8")
    "json", "map" -> ContentType.Application.Json
    "css" -> ContentType.Text.CSS
    "wasm" -> ContentType("application", "wasm")
    "png" -> ContentType.Image.PNG
    "jpg", "jpeg" -> ContentType.Image.JPEG
    "gif" -> ContentType.Image.GIF
    "svg" -> ContentType.Image.SVG
    "ico" -> ContentType("image", "x-icon")
    "webp" -> ContentType("image", "webp")
    "otf" -> ContentType("font", "otf")
    "ttf" -> ContentType("font", "ttf")
    "woff" -> ContentType("font", "woff")
    "woff2" -> ContentType("font", "woff2")
    "txt" -> ContentType.Text.Plain.withParameter("charset", "utf-8")
    else -> ContentType.Application.OctetStream
}

/**
 * Serves the browser version of the app at `/` from [source]. Registered as a catch-all, so every
 * explicit API route still wins (Ktor prefers the more specific route); a path with no matching
 * file falls through to the normal JSON 404.
 *
 * Flutter's web output keeps fixed file names (`main.dart.js`, not content-hashed ones), so every
 * file is sent with `Cache-Control: no-cache` plus an ETag: a browser revalidates each load and
 * gets a cheap 304 until the server is updated with a new build.
 */
fun Route.webUiRoutes(source: WebUiSource) {
    suspend fun ApplicationCall.serveWebFile(withBody: Boolean) {
        val path = normalizeWebPath(request.path().decodeURLPart()) ?: return
        // The API lives under /api and must keep answering JSON 404s, never the app's files.
        if (path == "api" || path.startsWith("api/")) return

        val etag = "\"${source.version}\""
        response.header(HttpHeaders.CacheControl, "no-cache")
        response.header(HttpHeaders.ETag, etag)
        // Defence in depth for a page that holds patient data: never let it be framed elsewhere.
        response.header("X-Content-Type-Options", "nosniff")
        response.header("X-Frame-Options", "SAMEORIGIN")

        val stream = source.open(path) ?: return
        if (request.header(HttpHeaders.IfNoneMatch) == etag) {
            stream.close()
            respond(HttpStatusCode.NotModified)
            return
        }
        val type = contentTypeForWebPath(path)
        val length = source.size(path)
        if (!withBody) {
            stream.close()
            respond(object : OutgoingContent.NoContent() {
                override val contentType = type
                override val contentLength = length
            })
            return
        }
        respond(object : OutgoingContent.ReadChannelContent() {
            override val contentType = type
            override val contentLength = length
            override fun readFrom() = stream.toByteReadChannel()
        })
    }

    get("/{path...}") { call.serveWebFile(withBody = true) }
    head("/{path...}") { call.serveWebFile(withBody = false) }
}
