package com.clinichost.app.service

import android.content.Context
import android.provider.Settings
import com.clinicsystem.api.control.ApplyResult
import com.clinicsystem.api.control.HostSetting
import com.clinicsystem.api.control.ServerHostControl

/** The `/server-admin` web page's view of this app's [ServerSettingsStore]. */
class AndroidServerHostControl(context: Context) : ServerHostControl {
    private val app = context.applicationContext
    private val settings = ServerSettingsStore(app)

    override val platformLabel = "أندرويد"

    override fun settings(): List<HostSetting> = listOf(
        HostSetting(PORT, "منفذ الخادم (HTTP)", "int", settings.port.toString(), NET, "التطبيقات تتصل به. الافتراضي 8080.", 1024, 65535),
        HostSetting(HTTPS_PORT, "منفذ الاتصال الآمن (HTTPS)", "int", settings.httpsPort.toString(), NET, "الافتراضي 8443.", 1024, 65535),
        HostSetting(LOCAL_HTTPS, "اتصال آمن بدون إنترنت (شهادة محلية)", "bool", settings.localHttpsEnabled.toString(), NET, "مطلوب للكاميرا والإشعارات في نسخة الويب."),
        HostSetting(HOST_NAME, "اسم السيرفر على الشبكة", "text", settings.localHostName, NET, "يصير العنوان: <الاسم>.local"),
        HostSetting(AUTO_START, "تشغيل السيرفر تلقائياً عند تشغيل الجهاز", "bool", settings.autoStartOnBoot.toString(), RUN),
        HostSetting(AUTO_BACKUP, "نسخة احتياطية تلقائية كل يوم", "bool", settings.autoBackupEnabled.toString(), RUN, "يتوقف الخادم لحظات أثناء النسخ."),
        HostSetting(HOTSPOT_SSID, "اسم نقطة الاتصال", "text", settings.hotspotSsid.orEmpty(), HOTSPOT, "فارغ = يختاره أندرويد. يُطبَّق عند تشغيل نقطة الاتصال القادم."),
        HostSetting(HOTSPOT_PASSWORD, "كلمة سر نقطة الاتصال", "secret", settings.hotspotPassword.orEmpty(), HOTSPOT, "8 أحرف على الأقل."),
        HostSetting(SMS_ENABLED, "التحكم بالسيرفر برسائل SMS", "bool", settings.smsControlEnabled.toString(), SMS, "يحتاج شريحة في هذا الجهاز وإذن استقبال الرسائل من تطبيق السيرفر."),
        HostSetting(SMS_CODE, "رمز الرسائل", "secret", settings.smsControlCode.orEmpty(), SMS, "يُكتب في آخر كل رسالة، مثل: تشغيل 4821. أربعة أحرف أو أرقام على الأقل."),
        HostSetting(SMS_NUMBERS, "الأرقام المسموح لها", "text", settings.smsControlNumbers, SMS, "افصل بينها بفاصلة. فارغ = أي رقم يعرف الرمز."),
        HostSetting(AI_ENABLED, "تفعيل ميزات الذكاء الاصطناعي", "bool", settings.aiEnabled.toString(), AI, "تحتاج مفتاح Anthropic وإنترنت."),
        HostSetting(AI_KEY, "مفتاح Anthropic API", "secret", settings.anthropicApiKey.orEmpty(), AI),
    ) + settings.ntfy.hostSettings()

    override fun apply(changes: Map<String, String>): ApplyResult {
        // Check everything first, so a refused value leaves nothing half-saved.
        val port = changes[PORT]?.toInt() ?: settings.port
        val httpsPort = changes[HTTPS_PORT]?.toInt() ?: settings.httpsPort
        require(port != httpsPort) { "منفذ الخادم ومنفذ الاتصال الآمن يجب أن يختلفا." }
        changes[HOST_NAME]?.let {
            require(it.removeSuffix(".local").matches(Regex("[a-zA-Z0-9-]{1,40}"))) { "اسم السيرفر: حروف إنجليزية وأرقام و - فقط." }
        }
        changes[HOTSPOT_PASSWORD]?.let { require(it.isEmpty() || it.length >= 8) { "كلمة سر نقطة الاتصال 8 أحرف على الأقل." } }
        changes[SMS_CODE]?.let { require(it.isEmpty() || (it.length >= 4 && !it.contains(' '))) { "رمز الرسائل 4 أحرف أو أرقام على الأقل، بدون مسافات." } }
        val smsOn = changes[SMS_ENABLED]?.toBoolean() ?: settings.smsControlEnabled
        val code = changes[SMS_CODE] ?: settings.smsControlCode
        require(!smsOn || !code.isNullOrEmpty()) { "عيّن رمز الرسائل قبل تفعيل التحكم برسائل SMS." }

        val ntfy = settings.ntfy.withChanges(changes)

        var restart = false
        if (ntfy != settings.ntfy) settings.ntfy = ntfy
        for ((key, value) in changes) {
            when (key) {
                PORT -> { settings.port = value.toInt(); restart = true }
                HTTPS_PORT -> { settings.httpsPort = value.toInt(); restart = true }
                LOCAL_HTTPS -> { settings.localHttpsEnabled = value.toBoolean(); restart = true }
                HOST_NAME -> { settings.localHostName = value; restart = true }
                AUTO_START -> settings.autoStartOnBoot = value.toBoolean()
                AUTO_BACKUP -> {
                    settings.autoBackupEnabled = value.toBoolean()
                    if (value.toBoolean()) BackupWorker.schedule(app) else BackupWorker.cancel(app)
                }
                HOTSPOT_SSID -> settings.hotspotSsid = value.takeIf { it.isNotEmpty() }
                HOTSPOT_PASSWORD -> settings.hotspotPassword = value.takeIf { it.isNotEmpty() }
                SMS_ENABLED -> settings.smsControlEnabled = value.toBoolean()
                SMS_CODE -> settings.smsControlCode = value
                SMS_NUMBERS -> settings.smsControlNumbers = value
                AI_ENABLED -> { settings.aiEnabled = value.toBoolean(); restart = true }
                AI_KEY -> { settings.anthropicApiKey = value; restart = true }
            }
        }
        if (restart) restart()
        return ApplyResult(
            if (restart) "حُفظت الإعدادات. يُعاد تشغيل السيرفر الآن ويعود خلال دقيقة." else "حُفظت الإعدادات.",
            restarting = restart,
        )
    }

    override fun ntfy() = settings.ntfy

    override fun restart() = ClinicHostForegroundService.restart(app)

    override fun info(): List<Pair<String, String>> = buildList {
        val st = ClinicHostForegroundService.statusFlow.value
        if (st is ServerStatus.Running) {
            add("عناوين الشبكة" to st.lanAddresses.joinToString("، ") { "$it:${st.port}" }.ifEmpty { "-" })
        }
        val battery = runCatching { DeviceStatus.battery(app).percent }.getOrNull()
        battery?.let { add("البطارية" to "$it%") }
        add("رسائل SMS" to if (settings.smsControlEnabled) "مفعّلة: تشغيل / إيقاف / إعادة / حالة + الرمز" else "غير مفعّلة")
    }

    override fun passwordHash(): String? = settings.serverPasswordHash

    override fun savePasswordHash(hash: String) {
        settings.serverPasswordHash = hash
    }

    /** The server licence is bound to this device: Android's ID (stays the same until a factory reset). */
    override fun machineFingerprint(): String? =
        runCatching { Settings.Secure.getString(app.contentResolver, Settings.Secure.ANDROID_ID) }.getOrNull()
            ?.takeIf { it.isNotBlank() }

    private companion object {
        const val NET = "الشبكة والاتصال"
        const val RUN = "التشغيل والنسخ الاحتياطي"
        const val HOTSPOT = "نقطة الاتصال (Hotspot)"
        const val SMS = "التحكم عن بُعد برسائل SMS"
        const val AI = "الذكاء الاصطناعي"
        const val PORT = "port"
        const val HTTPS_PORT = "https_port"
        const val LOCAL_HTTPS = "local_https"
        const val HOST_NAME = "host_name"
        const val AUTO_START = "auto_start"
        const val AUTO_BACKUP = "auto_backup"
        const val HOTSPOT_SSID = "hotspot_ssid"
        const val HOTSPOT_PASSWORD = "hotspot_password"
        const val SMS_ENABLED = "sms_enabled"
        const val SMS_CODE = "sms_code"
        const val SMS_NUMBERS = "sms_numbers"
        const val AI_ENABLED = "ai_enabled"
        const val AI_KEY = "ai_key"
    }
}
