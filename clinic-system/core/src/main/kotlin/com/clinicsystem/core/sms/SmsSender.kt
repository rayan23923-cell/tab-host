package com.clinicsystem.core.sms

sealed class SmsSendResult {
    object Sent : SmsSendResult()
    data class Failed(val reason: String) : SmsSendResult()
    object Unavailable : SmsSendResult()
}

/**
 * Sends a plain SMS through whatever cellular capability the host device offers. `:core` (and
 * every module downstream of it, including `:api`) is plain JVM with no Android dependency, so
 * this stays an abstraction here — only `clinic-host` (an Android device that may have a SIM)
 * can meaningfully implement it, wiring a real implementation into `startServer` at the call
 * site (see `Application.kt`). Everywhere else this server runs (a plain JVM/docker deployment),
 * [NoOpSmsSender] answers [SmsSendResult.Unavailable] rather than the server failing to start.
 */
interface SmsSender {
    fun send(phoneNumber: String, message: String): SmsSendResult
    fun isAvailable(): Boolean
}

object NoOpSmsSender : SmsSender {
    override fun send(phoneNumber: String, message: String): SmsSendResult = SmsSendResult.Unavailable
    override fun isAvailable(): Boolean = false
}
