package com.clinichost.app.service

import android.content.Context
import android.content.pm.PackageManager
import android.telephony.SmsManager

sealed class SmsResult {
    object Sent : SmsResult()
    data class Failed(val reason: String) : SmsResult()
}

/**
 * Sends plain SMS (e.g. appointment/queue reminders) via the device's own cellular radio —
 * only meaningful on a `clinic-host` install running on hardware with a SIM, which is why every
 * entry point here starts with [isAvailable]. Most Android tablets (including the one this
 * project has been tested on) are Wi-Fi-only and report no telephony hardware at all; phones
 * typically do, but still need an inserted, active SIM to actually send anything — confirmed
 * during this integration: real telephony hardware without a SIM reports `hasSystemFeature ==
 * true` but every send still fails, which is why [SmsResult.Failed] carries a reason instead of
 * this being a fire-and-forget call.
 *
 * Deliberately not wired to a specific business trigger (e.g. "N hours before an appointment")
 * yet: `clinic-system` doesn't have a scheduled-appointments domain today, only real-time
 * `:queue` entries, so there's no "when" to hang an automatic reminder off without first
 * deciding what a reminder means here. This is the reusable sending capability that a future
 * trigger — automatic or a manual "send reminder" button somewhere with patient context — would
 * call.
 */
object SmsReminderSender {

    fun isAvailable(context: Context): Boolean =
        context.applicationContext.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)

    /** [phoneNumber] must already be in the format the destination network expects (e.g. with a
     * country code) — no normalization is attempted here. */
    fun send(context: Context, phoneNumber: String, message: String): SmsResult {
        if (!isAvailable(context)) {
            return SmsResult.Failed("This device has no cellular radio (Wi-Fi-only hardware)")
        }
        return try {
            // Not context.getSystemService(SmsManager::class.java): that overload only exists
            // from API 31 and returns null below it — confirmed on a real API 27 device, where
            // it crashed the call with a NullPointerException. SmsManager.getDefault() is the
            // static factory that has worked since API 4 and covers this app's minSdk (26).
            @Suppress("DEPRECATION")
            val smsManager = SmsManager.getDefault()
            val parts = smsManager.divideMessage(message)
            if (parts.size > 1) {
                smsManager.sendMultipartTextMessage(phoneNumber, null, parts, null, null)
            } else {
                smsManager.sendTextMessage(phoneNumber, null, message, null, null)
            }
            SmsResult.Sent
        } catch (e: Exception) {
            SmsResult.Failed(e.message ?: e.toString())
        }
    }
}
