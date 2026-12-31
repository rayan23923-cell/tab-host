package com.clinicsystem.api.license

import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.time.Instant
import java.util.Base64
import javax.sql.DataSource
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("License")

/** Why an activation did not go through; [message] is Arabic, for the person activating. */
class LicenseActivationException(val code: String, override val message: String, val unreachable: Boolean = false) :
    RuntimeException(message)

/**
 * The server's licence: a free trial from the first start, then a code from the licensing portal on the hosting
 * (the same portal as the clinic system's other editions). The portal binds the code to this machine and signs it.
 * After activation the server checks in with the portal now and then; when the code is stopped or released there,
 * the server stops serving the apps, and starts again once the code is started again there.
 *
 * Nothing goes over the network until someone activates: the trial needs no internet. A check-in that cannot reach
 * the portal changes nothing, so a clinic without internet keeps working.
 */
class LicenseManager(
    private val file: File,
    private val dataSource: DataSource?,
    val machineId: String,
    private val portal: LicensePortal,
    private val clock: () -> Long = System::currentTimeMillis,
    private val machineName: String = defaultMachineName(),
    val trialDays: Int = TRIAL_DAYS,
) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val lock = Any()

    @Volatile
    private var data: LicenseFile = load()

    @Volatile
    private var verified: LicenseInfo? = data.license?.let { verify(it, data.pinnedKey) }

    init {
        synchronized(lock) {
            val now = clock()
            val fromDb = readTrialStartFromDb()
            val start = listOfNotNull(data.trialStartedAt, fromDb).minOrNull() ?: now
            if (data.trialStartedAt != start || data.lastSeenAt == null) {
                data = data.copy(trialStartedAt = start, lastSeenAt = maxOf(now, data.lastSeenAt ?: 0))
                save()
            }
            if (fromDb != start) writeTrialStartToDb(start)
        }
    }

    /** The time used for the trial: never earlier than a time this server has already seen. */
    private fun now(): Long {
        val real = clock()
        val seen = data.lastSeenAt ?: 0
        if (real > seen + SEEN_SAVE_MS) {
            synchronized(lock) {
                data = data.copy(lastSeenAt = real)
                save()
            }
        }
        return maxOf(real, seen)
    }

    fun state(): LicenseState {
        if (verified != null) return if (data.stopped) LicenseState.STOPPED else LicenseState.ACTIVE
        return if (now() < trialEndsAt()) LicenseState.TRIAL else LicenseState.EXPIRED
    }

    private fun trialEndsAt(): Long = (data.trialStartedAt ?: clock()) + trialDays * DAY_MS

    fun status(): LicenseStatus {
        val state = state()
        val info = verified
        val left = if (info != null) 0 else (((trialEndsAt() - now()).coerceAtLeast(0) + DAY_MS - 1) / DAY_MS).toInt()
        val message = when (state) {
            LicenseState.TRIAL -> "النسخة التجريبية: باقي $left ${daysWord(left)}. فعّل السيرفر برمز من إدارة النظام قبل انتهائها."
            LicenseState.EXPIRED -> "انتهت الفترة التجريبية. يمكن عرض البيانات فقط حتى يُفعَّل السيرفر برمز تفعيل."
            LicenseState.ACTIVE -> "السيرفر مفعّل."
            LicenseState.STOPPED -> "السيرفر موقوف من إدارة التراخيص. راجع إدارة النظام لإعادة تشغيله."
        }
        return LicenseStatus(
            state = state.name,
            machineId = machineId,
            trialDays = trialDays,
            trialDaysLeft = left,
            trialEndsAt = if (info == null) Instant.ofEpochMilli(trialEndsAt()).toString() else null,
            licensedTo = info?.licensedTo,
            code = info?.code?.let(::maskCode),
            activatedAt = info?.activatedAt,
            lastCheckAt = data.lastCheckAt?.let { Instant.ofEpochMilli(it).toString() },
            message = message,
        )
    }

    /** Activates with a code from the portal. Throws [LicenseActivationException] with the reason. */
    fun activate(rawCode: String): LicenseStatus {
        val code = normalizeCode(rawCode)
        if (!CODE_PATTERN.matches(code)) {
            throw LicenseActivationException("LICENSE_CODE_INVALID", "رمز التفعيل غير صحيح. الصيغة: XXXX-XXXX-XXXX-XXXX")
        }
        val result = try {
            portal.activate(code, machineId, machineName)
        } catch (e: IOException) {
            logger.warn("Licensing portal unreachable: {}", e.message)
            throw LicenseActivationException("LICENSE_SERVER_UNREACHABLE", "تعذّر الاتصال بخادم التراخيص. تأكد من اتصال جهاز السيرفر بالإنترنت ثم حاول مجدداً.", unreachable = true)
        }
        val license = when (result) {
            is ActivationResult.Refused -> throw LicenseActivationException("LICENSE_REFUSED", result.message)
            is ActivationResult.Activated -> result.license
        }
        val pinned = data.pinnedKey
        if (pinned != null && pinned != license.publicKey) {
            throw LicenseActivationException("LICENSE_INVALID", "الترخيص الذي وصل غير موقّع من خادم التراخيص المعتمد.")
        }
        val info = verify(license, license.publicKey)
            ?: throw LicenseActivationException("LICENSE_INVALID", "الترخيص الذي وصل غير صالح لهذا السيرفر.")
        synchronized(lock) {
            data = data.copy(license = license, pinnedKey = license.publicKey, stopped = false, lastCheckAt = clock())
            verified = info
            save()
        }
        logger.info("Server activated for {}", info.licensedTo)
        return status()
    }

    /** Asks the portal whether the code is still on; returns the state afterwards. Does nothing before activation. */
    fun checkIn(): LicenseState {
        val info = verified ?: return state()
        when (portal.check(info.code, machineId)) {
            CheckResult.ACTIVE -> update(stopped = false)
            CheckResult.STOPPED -> update(stopped = true)
            CheckResult.UNREACHABLE -> Unit
        }
        return state()
    }

    private fun update(stopped: Boolean) {
        synchronized(lock) {
            if (data.stopped != stopped) logger.warn(if (stopped) "SERVER STOPPED by the licensing portal" else "Server started again by the licensing portal")
            data = data.copy(stopped = stopped, lastCheckAt = clock())
            save()
        }
    }

    /** How long until the next check-in: often while stopped, so starting it again in the portal takes effect soon. */
    fun nextCheckDelayMs(): Long = when {
        verified == null -> IDLE_CHECK_MS
        data.stopped -> STOPPED_CHECK_MS
        else -> ACTIVE_CHECK_MS
    }

    private fun verify(license: SignedLicense, key: String?): LicenseInfo? = runCatching {
        val decoder = Base64.getDecoder()
        val publicKey = decoder.decode(key ?: return null)
        val signature = decoder.decode(license.signature)
        if (!Ed25519.verify(publicKey, license.payload.toByteArray(Charsets.UTF_8), signature)) return null
        val payload = json.parseToJsonElement(license.payload).jsonObject
        fun field(name: String) = payload[name]?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() }
        val info = LicenseInfo(
            code = field("code") ?: return null,
            product = field("product") ?: return null,
            licensedTo = field("university").orEmpty(),
            machineId = field("machine_id") ?: return null,
            activatedAt = field("activated_at"),
        )
        if (info.product != PRODUCT || info.machineId != machineId) return null
        info
    }.getOrNull()

    private fun load(): LicenseFile = runCatching {
        if (file.exists()) json.decodeFromString(LicenseFile.serializer(), file.readText()) else LicenseFile()
    }.getOrElse {
        logger.warn("Licence file unreadable, starting from the database's trial date: {}", it.message)
        LicenseFile()
    }

    private fun save() {
        runCatching {
            file.parentFile?.mkdirs()
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(json.encodeToString(LicenseFile.serializer(), data))
            if (!tmp.renameTo(file)) {
                file.delete()
                tmp.renameTo(file)
            }
        }.onFailure { logger.warn("Could not save the licence file: {}", it.message) }
    }

    private fun readTrialStartFromDb(): Long? = runCatching {
        val ds = dataSource ?: return null
        ds.connection.use { c ->
            c.createStatement().use { it.execute("CREATE TABLE IF NOT EXISTS license_meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)") }
            c.prepareStatement("SELECT v FROM license_meta WHERE k = ?").use { s ->
                s.setString(1, TRIAL_KEY)
                s.executeQuery().use { r -> if (r.next()) r.getString(1).toLongOrNull() else null }
            }
        }
    }.onFailure { logger.warn("Could not read the trial date: {}", it.message) }.getOrNull()

    private fun writeTrialStartToDb(start: Long) {
        runCatching {
            val ds = dataSource ?: return
            ds.connection.use { c ->
                c.createStatement().use { it.execute("CREATE TABLE IF NOT EXISTS license_meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)") }
                c.prepareStatement("INSERT OR REPLACE INTO license_meta (k, v) VALUES (?, ?)").use { s ->
                    s.setString(1, TRIAL_KEY)
                    s.setString(2, start.toString())
                    s.executeUpdate()
                }
            }
        }.onFailure { logger.warn("Could not save the trial date: {}", it.message) }
    }

    companion object {
        /** This server's product in the licensing portal. */
        const val PRODUCT = "clinichost"
        /** Counted from the stored first start, so raising it also extends (or reopens) trials already begun. */
        const val TRIAL_DAYS = 28
        const val DEFAULT_PORTAL = "https://dental.azoclinic.duckdns.org"
        private const val TRIAL_KEY = "trial_started_at"
        private const val DAY_MS = 24L * 60 * 60 * 1000
        private const val SEEN_SAVE_MS = 10L * 60 * 1000
        const val ACTIVE_CHECK_MS = 3L * 60 * 60 * 1000
        const val STOPPED_CHECK_MS = 10L * 60 * 1000
        const val IDLE_CHECK_MS = 60L * 60 * 1000
        private val CODE_PATTERN = Regex("^[A-Z0-9]{4}(-[A-Z0-9]{4}){3}$")

        fun normalizeCode(raw: String): String =
            raw.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }.chunked(4).joinToString("-")

        fun maskCode(code: String): String = code.split('-').mapIndexed { i, part -> if (i in 1..2) "••••" else part }.joinToString("-")

        private fun daysWord(n: Int) = when {
            n == 1 -> "يوم"
            n == 2 -> "يومان"
            n in 3..10 -> "أيام"
            else -> "يوماً"
        }

        private fun defaultMachineName(): String =
            runCatching { InetAddress.getLocalHost().hostName }.getOrNull()?.take(100) ?: "Clinic server"

        /**
         * The server's licence, kept beside the database: `<database name>-license.json`. The portal comes from
         * `CLINIC_LICENSE_SERVER` when set, for testing against another hosting.
         */
        fun create(databasePath: String, dataSource: DataSource?, hostFingerprint: String?, portalUrl: String? = null): LicenseManager {
            val db = File(databasePath).absoluteFile
            val dir = db.parentFile ?: File(".")
            val fingerprint = MachineId.deviceFingerprint(hostFingerprint, File(dir, "machine-id.txt"))
            val url = (portalUrl ?: System.getenv("CLINIC_LICENSE_SERVER"))?.trim()?.trimEnd('/')?.takeIf { it.startsWith("https://") }
                ?: DEFAULT_PORTAL
            return LicenseManager(
                file = File(dir, db.nameWithoutExtension + "-license.json"),
                dataSource = dataSource,
                machineId = MachineId.fromFingerprint(fingerprint),
                portal = HttpLicensePortal(url),
            )
        }
    }
}
