package com.clinicsystem.api.push

import com.clinicsystem.api.control.ServerControlCenter
import java.net.HttpURLConnection
import java.net.URI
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
        else -> null
    }

    companion object {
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
