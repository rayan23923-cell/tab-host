package com.clinicsystem.api.routes

import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.control.ServerHostControl
import com.clinicsystem.api.control.ServerPassword
import com.clinicsystem.api.license.LicenseActivationException
import com.clinicsystem.api.license.LicenseManager
import com.clinicsystem.api.license.LicenseStatus
import com.clinicsystem.api.plugins.clientAddress
import com.clinicsystem.api.plugins.isLoopbackAddress
import io.ktor.http.ContentType
import io.ktor.http.Cookie
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receiveText
import io.ktor.server.response.header
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import java.security.SecureRandom
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/**
 * `/server-admin`: a web page (Arabic) to change the hosting program's server settings and restart the server
 * from any browser on the clinic network, protected by its own server password.
 *
 * - The password is the host's ([ServerHostControl.passwordHash]); until one is set, it can only be created from
 *   the server device itself (http://127.0.0.1:<port>/server-admin) or in the host app, never from the network.
 * - Login gives an HttpOnly, SameSite=Strict session cookie (12 h, kept in memory, so a restart signs out).
 *   Every POST also needs the `X-Azo-Admin` header, which a page on another site cannot send without a CORS
 *   preflight this server never answers.
 * - 5 wrong passwords from one address lock that address out for 10 minutes.
 */
fun Route.serverAdminRoutes(
    host: () -> ServerHostControl? = { ServerControlCenter.host },
    clock: () -> Long = System::currentTimeMillis,
    license: () -> LicenseManager? = { null },
) {
    val sessions = ConcurrentHashMap<String, Long>()
    val failures = ConcurrentHashMap<String, MutableList<Long>>()

    fun ApplicationCall.isLocal(): Boolean = isLoopbackAddress(clientAddress())

    fun ApplicationCall.signedIn(): Boolean {
        val token = request.cookies[COOKIE] ?: return false
        val expires = sessions[token] ?: return false
        if (expires < clock()) {
            sessions.remove(token)
            return false
        }
        return true
    }

    fun lockedOut(address: String): Boolean {
        val now = clock()
        val list = failures[address] ?: return false
        synchronized(list) {
            list.removeAll { now - it > LOCK_MS }
            return list.size >= MAX_FAILURES
        }
    }

    fun recordFailure(address: String) {
        val list = failures.getOrPut(address) { mutableListOf() }
        synchronized(list) { list.add(clock()) }
    }

    suspend fun ApplicationCall.startSession() {
        val bytes = ByteArray(24).also { SecureRandom().nextBytes(it) }
        val token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
        val now = clock()
        sessions.entries.removeIf { it.value < now }
        sessions[token] = now + SESSION_MS
        response.cookies.append(
            Cookie(
                name = COOKIE,
                value = token,
                maxAge = (SESSION_MS / 1000).toInt(),
                path = "/server-admin",
                httpOnly = true,
                secure = request.headers["X-Forwarded-Proto"] == "https",
                extensions = mapOf("SameSite" to "Strict"),
            ),
        )
    }

    suspend fun ApplicationCall.json(body: JsonObject, status: HttpStatusCode = HttpStatusCode.OK) {
        response.header(HttpHeaders.CacheControl, "no-store")
        respondText(body.toString(), ContentType.Application.Json, status)
    }

    suspend fun ApplicationCall.error(message: String, status: HttpStatusCode) =
        json(buildJsonObject { put("error", message) }, status)

    /** Reads the JSON body of a POST; null (and an error already sent) when the request is not acceptable. */
    suspend fun ApplicationCall.postBody(needSession: Boolean): JsonObject? {
        if (request.headers[CSRF_HEADER] != "1") {
            error("طلب غير مسموح.", HttpStatusCode.Forbidden)
            return null
        }
        if (needSession && !signedIn()) {
            error("انتهت الجلسة. سجّل الدخول من جديد.", HttpStatusCode.Unauthorized)
            return null
        }
        return runCatching { Json.parseToJsonElement(receiveText()).jsonObject }.getOrElse { JsonObject(emptyMap()) }
    }

    fun JsonObject.text(key: String): String = this[key]?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() } ?: ""

    route("/server-admin") {
        get {
            call.response.header(HttpHeaders.CacheControl, "no-store")
            call.response.header("X-Frame-Options", "DENY")
            call.respondText(serverAdminPage(), ContentType.Text.Html.withParameter("charset", "utf-8"))
        }

        get("/api/state") {
            val h = host()
            call.json(
                buildJsonObject {
                    put("available", h != null)
                    put("platform", h?.platformLabel ?: "")
                    put("passwordSet", h?.passwordHash() != null)
                    put("local", call.isLocal())
                    put("signedIn", h != null && call.signedIn())
                },
            )
        }

        post("/api/setup") {
            val body = call.postBody(needSession = false) ?: return@post
            val h = host() ?: return@post call.error("صفحة الإعدادات غير متاحة على هذا الخادم.", HttpStatusCode.NotFound)
            if (h.passwordHash() != null) return@post call.error("كلمة السر معيّنة مسبقاً. سجّل الدخول بها.", HttpStatusCode.Conflict)
            if (!call.isLocal()) {
                return@post call.error("لأول مرة تُعيَّن كلمة السر من جهاز السيرفر نفسه أو من تطبيق السيرفر.", HttpStatusCode.Forbidden)
            }
            val password = body.text("password")
            ServerPassword.problem(password)?.let { return@post call.error(it, HttpStatusCode.BadRequest) }
            h.savePasswordHash(ServerPassword.hash(password))
            call.startSession()
            call.json(buildJsonObject { put("ok", true) })
        }

        post("/api/login") {
            val body = call.postBody(needSession = false) ?: return@post
            val h = host() ?: return@post call.error("صفحة الإعدادات غير متاحة على هذا الخادم.", HttpStatusCode.NotFound)
            val address = call.clientAddress()
            if (lockedOut(address)) {
                return@post call.error("محاولات خاطئة كثيرة. انتظر 10 دقائق ثم حاول مجدداً.", HttpStatusCode.TooManyRequests)
            }
            val stored = h.passwordHash() ?: return@post call.error("لم تُعيَّن كلمة سر للسيرفر بعد.", HttpStatusCode.Conflict)
            if (!ServerPassword.verify(body.text("password"), stored)) {
                recordFailure(address)
                return@post call.error("كلمة السر غير صحيحة.", HttpStatusCode.Unauthorized)
            }
            failures.remove(address)
            call.startSession()
            call.json(buildJsonObject { put("ok", true) })
        }

        post("/api/logout") {
            call.request.cookies[COOKIE]?.let { sessions.remove(it) }
            call.response.cookies.append(Cookie(name = COOKIE, value = "", maxAge = 0, path = "/server-admin"))
            call.json(buildJsonObject { put("ok", true) })
        }

        get("/api/settings") {
            val h = host() ?: return@get call.error("غير متاح.", HttpStatusCode.NotFound)
            if (!call.signedIn()) return@get call.error("سجّل الدخول أولاً.", HttpStatusCode.Unauthorized)
            call.json(
                buildJsonObject {
                    put("platform", h.platformLabel)
                    putJsonArray("info") {
                        h.info().forEach { (label, value) -> addJsonObject { put("label", label); put("value", value) } }
                    }
                    putJsonArray("settings") {
                        h.settings().forEach { s ->
                            addJsonObject {
                                put("key", s.key)
                                put("label", s.label)
                                put("type", s.type)
                                put("group", s.group)
                                // A secret's value never leaves the server; the page only learns whether one is set.
                                if (s.type == "secret") put("isSet", s.value.isNotEmpty()) else put("value", s.value)
                                s.hint?.let { put("hint", it) }
                                s.min?.let { put("min", it) }
                                s.max?.let { put("max", it) }
                                if (s.choices.isNotEmpty()) {
                                    putJsonArray("choices") {
                                        s.choices.forEach { (v, l) -> addJsonObject { put("value", v); put("label", l) } }
                                    }
                                }
                            }
                        }
                    }
                },
            )
        }

        post("/api/settings") {
            val body = call.postBody(needSession = true) ?: return@post
            val h = host() ?: return@post call.error("غير متاح.", HttpStatusCode.NotFound)
            val known = h.settings().associateBy { it.key }
            val values = (body["values"] as? JsonObject).orEmpty()
            val changes = LinkedHashMap<String, String>()
            for ((key, raw) in values) {
                val setting = known[key] ?: continue
                val value = (raw as? JsonPrimitive)?.contentOrNull ?: continue
                val clean = when (setting.type) {
                    "bool" -> if (value == "true" || value == "1") "true" else "false"
                    "int" -> {
                        val n = value.trim().toIntOrNull()
                            ?: return@post call.error("«${setting.label}» يجب أن يكون رقماً.", HttpStatusCode.BadRequest)
                        if ((setting.min != null && n < setting.min) || (setting.max != null && n > setting.max)) {
                            return@post call.error("«${setting.label}» بين ${setting.min} و ${setting.max}.", HttpStatusCode.BadRequest)
                        }
                        n.toString()
                    }
                    "choice" -> value.takeIf { v -> setting.choices.any { it.first == v } }
                        ?: return@post call.error("قيمة غير صالحة لـ «${setting.label}».", HttpStatusCode.BadRequest)
                    else -> value.trim()
                }
                if (setting.type == "secret" && clean.isEmpty() && body["clear"]?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() } != key) continue
                if (setting.type != "secret" && clean == setting.value) continue
                changes[key] = clean
            }
            if (changes.isEmpty()) return@post call.json(buildJsonObject { put("message", "لا توجد تغييرات."); put("restarting", false) })
            val result = runCatching { h.apply(changes) }.getOrElse {
                return@post call.error(it.message ?: "تعذّر حفظ الإعدادات.", HttpStatusCode.BadRequest)
            }
            call.json(buildJsonObject { put("message", result.message); put("restarting", result.restarting) })
        }

        post("/api/password") {
            val body = call.postBody(needSession = true) ?: return@post
            val h = host() ?: return@post call.error("غير متاح.", HttpStatusCode.NotFound)
            val address = call.clientAddress()
            if (lockedOut(address)) return@post call.error("محاولات خاطئة كثيرة. انتظر 10 دقائق.", HttpStatusCode.TooManyRequests)
            if (!ServerPassword.verify(body.text("current"), h.passwordHash())) {
                recordFailure(address)
                return@post call.error("كلمة السر الحالية غير صحيحة.", HttpStatusCode.Unauthorized)
            }
            val next = body.text("password")
            ServerPassword.problem(next)?.let { return@post call.error(it, HttpStatusCode.BadRequest) }
            h.savePasswordHash(ServerPassword.hash(next))
            // Everyone else signed in with the old password is signed out; this browser stays in.
            val mine = call.request.cookies[COOKIE]
            sessions.keys.removeIf { it != mine }
            call.json(buildJsonObject { put("ok", true) })
        }

        get("/api/license") {
            val l = license() ?: return@get call.error("غير متاح.", HttpStatusCode.NotFound)
            if (host() == null || !call.signedIn()) return@get call.error("سجّل الدخول أولاً.", HttpStatusCode.Unauthorized)
            call.json(Json.encodeToJsonElement(LicenseStatus.serializer(), l.status()).jsonObject)
        }

        post("/api/license/activate") {
            val body = call.postBody(needSession = true) ?: return@post
            val l = license() ?: return@post call.error("غير متاح.", HttpStatusCode.NotFound)
            val code = body.text("code").trim()
            if (code.isEmpty()) return@post call.error("اكتب رمز التفعيل.", HttpStatusCode.BadRequest)
            val status = try {
                withContext(Dispatchers.IO) { l.activate(code) }
            } catch (e: LicenseActivationException) {
                return@post call.error(e.message, if (e.unreachable) HttpStatusCode.ServiceUnavailable else HttpStatusCode.BadRequest)
            }
            call.json(Json.encodeToJsonElement(LicenseStatus.serializer(), status).jsonObject)
        }

        post("/api/license/check") {
            call.postBody(needSession = true) ?: return@post
            val l = license() ?: return@post call.error("غير متاح.", HttpStatusCode.NotFound)
            withContext(Dispatchers.IO) { l.checkIn() }
            call.json(Json.encodeToJsonElement(LicenseStatus.serializer(), l.status()).jsonObject)
        }

        post("/api/restart") {
            call.postBody(needSession = true) ?: return@post
            val h = host() ?: return@post call.error("غير متاح.", HttpStatusCode.NotFound)
            h.restart()
            call.json(buildJsonObject { put("ok", true) })
        }
    }
}

private const val COOKIE = "azo_server_admin"
private const val CSRF_HEADER = "X-Azo-Admin"
private const val SESSION_MS = 12L * 60 * 60 * 1000
private const val LOCK_MS = 10L * 60 * 1000
private const val MAX_FAILURES = 5

