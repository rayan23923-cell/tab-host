package com.clinicsystem.api.push

import com.clinicsystem.api.control.HostSetting
import com.clinicsystem.api.control.ServerControlCenter
import java.net.HttpURLConnection
import java.net.URI
import java.security.SecureRandom
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import org.slf4j.LoggerFactory

/**
 * Where to send phone notifications through ntfy (https://ntfy.sh or the clinic's own ntfy server).
 * Anyone who knows [topic] can read what is sent to it, so the topic is a long random name and
 * patient names are left out unless [includeDetails] is on.
 */
data class NtfySettings(
    val enabled: Boolean,
    val server: String,
    val topic: String,
    val token: String? = null,
    val includeDetails: Boolean = false,
) {
    /** Null when usable, otherwise the Arabic reason. */
    fun problem(): String? = when {
        !isValidServer(server) -> "عنوان سيرفر ntfy غير صالح. مثال: $DEFAULT_SERVER"
        !isValidTopic(topic) -> "اسم قناة ntfy غير صالح: حروف إنجليزية وأرقام و - و _ فقط، حتى 64."
        token.orEmpty().any { it !in '!'..'~' } -> "رمز ntfy غير صالح."
        else -> null
    }

    /** These settings as the `/server-admin` page shows them, the same on every host program. */
    fun hostSettings(): List<HostSetting> = listOf(
        HostSetting(KEY_ENABLED, "إرسال الإشعارات إلى الهواتف عبر ntfy", "bool", enabled.toString(), GROUP, "يحتاج إنترنت على جهاز السيرفر. ثبّت تطبيق ntfy على الهاتف واشترك في القناة أدناه."),
        HostSetting(KEY_TOPIC, "اسم القناة (Topic)", "text", topic, GROUP, "سرّي: كل من يعرفه يقرأ الإشعارات. اتركه فارغاً لتوليد اسم جديد."),
        HostSetting(KEY_DETAILS, "إظهار أسماء المرضى في الإشعار", "bool", includeDetails.toString(), GROUP, "عند الإيقاف يصل العنوان فقط، مثل «طلب تحليل جديد»."),
        HostSetting(KEY_SERVER, "سيرفر ntfy", "text", server, GROUP, "الافتراضي $DEFAULT_SERVER، أو عنوان سيرفر ntfy خاص بالعيادة."),
        HostSetting(KEY_TOKEN, "رمز الدخول إلى ntfy (اختياري)", "secret", token.orEmpty(), GROUP, "فقط إذا كانت القناة محمية بحساب."),
    )

    /** These settings with the page's [changes] on top. Throws [IllegalArgumentException] in Arabic for a bad value. */
    fun withChanges(changes: Map<String, String>): NtfySettings {
        val next = NtfySettings(
            enabled = changes[KEY_ENABLED]?.toBoolean() ?: enabled,
            server = (changes[KEY_SERVER] ?: server).ifEmpty { DEFAULT_SERVER },
            topic = changes[KEY_TOPIC] ?: topic,
            token = (changes[KEY_TOKEN] ?: token)?.takeIf { it.isNotEmpty() },
            includeDetails = changes[KEY_DETAILS]?.toBoolean() ?: includeDetails,
        )
        // An empty topic is fine here: the host makes a new random one when it saves.
        (if (next.topic.isEmpty()) next.copy(topic = "new") else next).problem()?.let { throw IllegalArgumentException(it) }
        return next
    }

    companion object {
        const val KEY_ENABLED = "NTFY_ENABLED"
        const val KEY_TOPIC = "NTFY_TOPIC"
        const val KEY_DETAILS = "NTFY_DETAILS"
        const val KEY_SERVER = "NTFY_SERVER"
        const val KEY_TOKEN = "NTFY_TOKEN"
        private const val GROUP = "إشعارات الهواتف (ntfy)"

        /** Anyone who knows the topic can read it, so it must not be guessable (60 random bits). */
        fun newTopic(): String {
            val letters = "abcdefghjkmnpqrstuvwxyz023456789"
            val random = SecureRandom()
            return "azo-" + (1..12).map { letters[random.nextInt(letters.length)] }.joinToString("")
        }

        const val DEFAULT_SERVER = "https://ntfy.sh"

        fun isValidServer(value: String) = Regex("https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?/?").matches(value)

        fun isValidTopic(value: String) = Regex("[A-Za-z0-9_-]{1,64}").matches(value)
    }
}

/**
 * A second way out for the clinic's notifications, next to the LAN WebSocket (`RealtimeHub`): the
 * same notices go to an ntfy topic, so they reach phones away from the clinic or with the app closed.
 * Needs internet on the server, so it is best effort: sends happen on one background thread, never
 * hold up a request, and are dropped (and logged) when they fail.
 */
object NtfyPush {
    private val logger = LoggerFactory.getLogger(NtfyPush::class.java)

    private val worker = ThreadPoolExecutor(
        1, 1, 30, TimeUnit.SECONDS, ArrayBlockingQueue(100),
        { r -> Thread(r, "ntfy-push").apply { isDaemon = true } },
        ThreadPoolExecutor.DiscardOldestPolicy(),
    ).apply { allowCoreThreadTimeOut(true) }

    /**
     * Queues one notification. [title] must be safe to show to anyone; [details] (names, free text) is
     * only sent when the clinic turned that on.
     */
    fun send(title: String, details: String, tag: String) {
        val settings = runCatching { ServerControlCenter.host?.ntfy() }.getOrNull() ?: return
        if (!settings.enabled) return
        worker.execute {
            runCatching { publish(settings, title, if (settings.includeDetails) details.ifBlank { HIDDEN_BODY } else HIDDEN_BODY, tag) }
                .onFailure { logger.warn("ntfy notification not sent: {}", it.message ?: it.toString()) }
        }
    }

    /** Sends a test message now, even while ntfy is switched off. Throws with an Arabic reason when it fails. */
    fun sendTest(settings: NtfySettings) =
        publish(settings, "إشعار تجريبي من سيرفر العيادة", "وصل الإشعار، والإعداد صحيح.", "white_check_mark")

    private fun publish(settings: NtfySettings, title: String, body: String, tag: String) {
        settings.problem()?.let { throw IllegalArgumentException(it) }
        // JSON sent to the server's root address: the header form can't carry Arabic text.
        val payload = buildJsonObject {
            put("topic", settings.topic)
            put("title", title.take(200))
            put("message", body.take(1000))
            put("priority", 4)
            putJsonArray("tags") { add(tag) }
        }.toString()
        val connection = URI(settings.server.trimEnd('/') + "/").toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.instanceFollowRedirects = false // a redirect would carry the token elsewhere
            connection.connectTimeout = 8_000
            connection.readTimeout = 10_000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            settings.token?.takeIf { it.isNotBlank() }?.let { connection.setRequestProperty("Authorization", "Bearer $it") }
            val status = try {
                connection.outputStream.use { it.write(payload.toByteArray()) }
                connection.responseCode
            } catch (e: java.io.IOException) {
                throw IllegalStateException("تعذّر الوصول إلى ${settings.server}. تأكد من اتصال السيرفر بالإنترنت.", e)
            }
            when (status) {
                in 200..299 -> Unit
                401, 403 -> throw IllegalStateException("رفض ntfy الإرسال: رمز الدخول (Token) غير صحيح أو لا يسمح بهذه القناة.")
                429 -> throw IllegalStateException("تجاوزت العيادة حد الإشعارات اليومي في ntfy. حاول لاحقاً.")
                else -> throw IllegalStateException("رد ntfy بالخطأ $status.")
            }
        } finally {
            connection.disconnect()
        }
    }

    private const val HIDDEN_BODY = "افتح تطبيق العيادة لرؤية التفاصيل."
}
