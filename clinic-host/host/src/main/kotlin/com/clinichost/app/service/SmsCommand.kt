package com.clinichost.app.service

/**
 * The SMS commands that control the server from another phone, e.g. «تشغيل 4821» or «azo stop 4821».
 * Pure Kotlin (no Android types) so it is unit-tested.
 */
enum class SmsCommand { START, STOP, RESTART, STATUS }

object SmsCommandParser {
    private val words = mapOf(
        "تشغيل" to SmsCommand.START, "شغل" to SmsCommand.START, "start" to SmsCommand.START, "on" to SmsCommand.START,
        "ايقاف" to SmsCommand.STOP, "اوقف" to SmsCommand.STOP, "اطفاء" to SmsCommand.STOP, "stop" to SmsCommand.STOP, "off" to SmsCommand.STOP,
        "اعاده" to SmsCommand.RESTART, "restart" to SmsCommand.RESTART,
        "حاله" to SmsCommand.STATUS, "status" to SmsCommand.STATUS,
    )

    /** Returns the command when [body] is a command carrying exactly [code]; null for anything else. */
    fun parse(body: String, code: String?): SmsCommand? {
        val secret = code?.let(::normalize)?.takeIf { it.isNotEmpty() } ?: return null
        val tokens = normalize(body).split(Regex("\\s+")).filter { it.isNotEmpty() && it != "azo" && it != "ازو" }
        if (tokens.size < 2 || tokens.size > 3) return null
        if (tokens.last() != secret) return null
        return words[tokens.first()]
    }

    /** Whether [sender] is one of the comma-separated [allowed] numbers (empty list = everyone). */
    fun senderAllowed(sender: String?, allowed: String): Boolean {
        val list = allowed.split(',', '،', ';', '\n').map(::digits).filter { it.length >= 6 }
        if (list.isEmpty()) return true
        val from = digits(sender ?: return false)
        if (from.length < 6) return false
        // Compare the last 9 digits so 0770…, +964770… and 964770… match each other.
        return list.any { it.takeLast(9) == from.takeLast(9) }
    }

    private fun digits(s: String): String = toAsciiDigits(s).filter(Char::isDigit)

    internal fun normalize(s: String): String = toAsciiDigits(s)
        .lowercase()
        .replace(Regex("[\\u064B-\\u0652\\u0640]"), "") // harakat, tatweel
        .replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا').replace('ة', 'ه').replace('ى', 'ي')
        .trim()

    private fun toAsciiDigits(s: String): String = buildString(s.length) {
        for (c in s) append(
            when (c) {
                in '٠'..'٩' -> '0' + (c - '٠')
                in '۰'..'۹' -> '0' + (c - '۰')
                else -> c
            },
        )
    }
}
