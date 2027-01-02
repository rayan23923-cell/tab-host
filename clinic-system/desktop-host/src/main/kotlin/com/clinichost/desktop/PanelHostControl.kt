package com.clinichost.desktop

import com.clinicsystem.api.control.ApplyResult
import com.clinicsystem.api.control.HostSetting
import com.clinicsystem.api.control.ServerHostControl
import com.clinicsystem.api.push.NtfySettings
import java.io.File
import java.util.Properties

/**
 * The `/server-admin` web page's view of the Windows control panel's settings (`panel-config.txt`, KEY=VALUE).
 * The panel owns that file, so changes go to it as request files it picks up (like `stop.request`, see
 * [ManagedMode]): `settings.request` (KEY=VALUE lines; the panel saves them and restarts the server when needed)
 * and `restart.request`. The server password's hash lives in this program's own `server-admin.properties`.
 */
class PanelHostControl(private val baseDir: File) : ServerHostControl {
    private val panelConfig = File(baseDir, "panel-config.txt")
    private val passwordFile = File(baseDir, "server-admin.properties")

    override val platformLabel = "ويندوز"

    private fun panelValues(): Map<String, String> {
        val values = LinkedHashMap<String, String>()
        DEFAULTS.forEach { (k, v) -> values[k] = v }
        runCatching {
            if (panelConfig.exists()) {
                panelConfig.readLines(Charsets.UTF_8).forEach { raw ->
                    val line = raw.trim().removePrefix("﻿")
                    if (line.isEmpty() || line.startsWith("#")) return@forEach
                    val eq = line.indexOf('=')
                    if (eq > 0) values[line.substring(0, eq).trim()] = line.substring(eq + 1).trim()
                }
            }
        }
        return values
    }

    override fun settings(): List<HostSetting> {
        val v = panelValues()
        fun b(key: String) = (v[key] == "1").toString()
        return listOf(
            HostSetting("HTTP_PORT", "منفذ الخادم (HTTP)", "int", v["HTTP_PORT"].orEmpty(), NET, "التطبيقات تتصل به. الافتراضي 8080.", 1, 65535),
            HostSetting("HTTPS_PORT", "منفذ الاتصال الآمن (HTTPS)", "int", v["HTTPS_PORT"].orEmpty(), NET, "الافتراضي 8443.", 1, 65535),
            HostSetting("LOCAL_HTTPS", "اتصال آمن بدون إنترنت (شهادة محلية)", "bool", b("LOCAL_HTTPS"), NET, "مطلوب للكاميرا والإشعارات في نسخة الويب."),
            HostSetting("HOST_NAME", "اسم السيرفر على الشبكة", "text", v["HOST_NAME"].orEmpty(), NET, "يصير العنوان: <الاسم>.local"),
            HostSetting("JAVA_MEMORY_MB", "ذاكرة الخادم (ميغابايت)", "int", v["JAVA_MEMORY_MB"].orEmpty(), NET, null, 256, 16384),
            HostSetting("AUTO_START_SERVER", "تشغيل الخادم عند فتح اللوحة", "bool", b("AUTO_START_SERVER"), RUN),
            HostSetting("AUTO_BACKUP", "نسخة احتياطية تلقائية كل يوم", "bool", b("AUTO_BACKUP"), RUN),
            HostSetting("KEEP_BACKUPS", "عدد النسخ التلقائية المحفوظة", "int", v["KEEP_BACKUPS"].orEmpty(), RUN, null, 1, 365),
            HostSetting("BACKUP_DIR", "مجلد النسخ الاحتياطية", "text", v["BACKUP_DIR"].orEmpty(), RUN, "فارغ = Documents\\AzoClinicBackups"),
            HostSetting("AUTO_UPDATE", "تحديث السيرفر تلقائياً", "bool", b("AUTO_UPDATE"), UPDATES),
            HostSetting("UPDATE_HOUR", "ساعة تثبيت التحديث (0 - 23)", "int", v["UPDATE_HOUR"].orEmpty(), UPDATES, "3 = الثالثة فجراً.", 0, 23),
            HostSetting("UPDATE_AT_ONCE", "تثبيت التحديث فور تنزيله", "bool", b("UPDATE_AT_ONCE"), UPDATES, "يتوقف الخادم دقيقة ولو أثناء الدوام."),
            HostSetting("NTFY_ENABLED", "إرسال الإشعارات إلى الهواتف عبر ntfy", "bool", b("NTFY_ENABLED"), NTFY, "يحتاج إنترنت على حاسوب السيرفر. ثبّت تطبيق ntfy على الهاتف واشترك في القناة أدناه."),
            HostSetting("NTFY_TOPIC", "اسم القناة (Topic)", "text", v["NTFY_TOPIC"].orEmpty(), NTFY, "سرّي: كل من يعرفه يقرأ الإشعارات. اتركه فارغاً لتوليد اسم جديد."),
            HostSetting("NTFY_DETAILS", "إظهار أسماء المرضى في الإشعار", "bool", b("NTFY_DETAILS"), NTFY, "عند الإيقاف يصل العنوان فقط، مثل «طلب تحليل جديد»."),
            HostSetting("NTFY_SERVER", "سيرفر ntfy", "text", v["NTFY_SERVER"].orEmpty(), NTFY, "الافتراضي ${NtfySettings.DEFAULT_SERVER}، أو عنوان سيرفر ntfy خاص بالعيادة."),
            HostSetting("NTFY_TOKEN", "رمز الدخول إلى ntfy (اختياري)", "secret", v["NTFY_TOKEN"].orEmpty(), NTFY, "فقط إذا كانت القناة محمية بحساب."),
        )
    }

    override fun apply(changes: Map<String, String>): ApplyResult {
        val current = panelValues()
        val http = changes["HTTP_PORT"] ?: current["HTTP_PORT"]
        val https = changes["HTTPS_PORT"] ?: current["HTTPS_PORT"]
        require(http != https) { "منفذ الخادم ومنفذ الاتصال الآمن يجب أن يختلفا." }
        changes["HOST_NAME"]?.let {
            require(it.removeSuffix(".local").matches(Regex("[a-zA-Z0-9-]{1,40}"))) { "اسم السيرفر: حروف إنجليزية وأرقام و - فقط." }
        }
        changes["BACKUP_DIR"]?.let { require('\n' !in it && '\r' !in it) { "مسار غير صالح." } }
        if (changes.keys.any { it.startsWith("NTFY_") }) {
            val merged = ntfySettings(current + changes)
            // An empty topic is fine here: the panel makes a new random one when it saves.
            (if (merged.topic.isEmpty()) merged.copy(topic = "new") else merged).problem()?.let { throw IllegalArgumentException(it) }
            require(merged.token.orEmpty().all { it in '!'..'~' }) { "رمز ntfy غير صالح." }
        }

        val lines = changes.map { (k, v) -> k + "=" + if (v == "true") "1" else if (v == "false") "0" else v }
        val request = File(baseDir, "settings.request")
        request.writeText(lines.joinToString("\n"), Charsets.UTF_8)
        val restarting = changes.keys.any { it in RESTART_KEYS }
        // The panel checks every second; wait a little so the page shows the saved values when it reloads.
        repeat(40) {
            if (!request.exists()) return ApplyResult(
                if (restarting) "حُفظت الإعدادات. يُعاد تشغيل السيرفر الآن ويعود خلال دقيقة." else "حُفظت الإعدادات.",
                restarting,
            )
            Thread.sleep(100)
        }
        return ApplyResult("أُرسلت الإعدادات إلى لوحة السيرفر وستُطبَّق خلال لحظات.", restarting)
    }

    override fun ntfy(): NtfySettings = ntfySettings(panelValues())

    private fun ntfySettings(v: Map<String, String>) = NtfySettings(
        enabled = v["NTFY_ENABLED"] in ON,
        server = v["NTFY_SERVER"].orEmpty().ifEmpty { NtfySettings.DEFAULT_SERVER },
        topic = v["NTFY_TOPIC"].orEmpty(),
        token = v["NTFY_TOKEN"]?.takeIf { it.isNotEmpty() },
        includeDetails = v["NTFY_DETAILS"] in ON,
    )

    override fun restart() {
        File(baseDir, "restart.request").writeText("restart", Charsets.UTF_8)
    }

    override fun info(): List<Pair<String, String>> = listOf(
        "عناوين الشبكة" to NetworkUtils.currentLanAddresses().joinToString("، ").ifEmpty { "-" },
        "مجلد البيانات" to baseDir.absolutePath,
    )

    override fun passwordHash(): String? = runCatching {
        if (!passwordFile.exists()) return null
        Properties().apply { passwordFile.inputStream().use { load(it) } }.getProperty("password_hash")?.takeIf { it.isNotBlank() }
    }.getOrNull()

    override fun savePasswordHash(hash: String) {
        val props = Properties()
        props.setProperty("password_hash", hash)
        passwordFile.outputStream().use { props.store(it, "Azo Clinic server password (PBKDF2 hash)") }
    }

    private companion object {
        const val NET = "الخادم والشبكة"
        const val RUN = "التشغيل والنسخ الاحتياطي"
        const val UPDATES = "التحديثات"
        const val NTFY = "إشعارات الهواتف (ntfy)"
        val ON = setOf("1", "true")
        val RESTART_KEYS = setOf("HTTP_PORT", "HTTPS_PORT", "LOCAL_HTTPS", "HOST_NAME", "JAVA_MEMORY_MB")
        val DEFAULTS = listOf(
            "HTTP_PORT" to "8080", "HTTPS_PORT" to "8443", "LOCAL_HTTPS" to "1", "HOST_NAME" to "azo-clinic",
            "AUTO_START_SERVER" to "1", "AUTO_BACKUP" to "1", "KEEP_BACKUPS" to "14", "BACKUP_DIR" to "",
            "JAVA_MEMORY_MB" to "1024", "AUTO_UPDATE" to "1", "UPDATE_HOUR" to "3", "UPDATE_AT_ONCE" to "0",
            "NTFY_ENABLED" to "0", "NTFY_SERVER" to NtfySettings.DEFAULT_SERVER, "NTFY_TOPIC" to "", "NTFY_TOKEN" to "", "NTFY_DETAILS" to "0",
        )
    }
}
