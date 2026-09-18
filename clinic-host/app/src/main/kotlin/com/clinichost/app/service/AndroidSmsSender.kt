package com.clinichost.app.service

import android.content.Context
import com.clinicsystem.core.sms.SmsSendResult
import com.clinicsystem.core.sms.SmsSender

/**
 * Bridges clinic-system's platform-agnostic [SmsSender] port to this device's own telephony
 * capability, which already exists as [SmsReminderSender] — that object was built ahead of any
 * caller (see its doc comment) with exactly this kind of injection in mind. Wired in at
 * [ClinicHostForegroundService]'s `startServer` call, the only place in this codebase that has
 * both an Android [Context] and the server's own startup call site.
 */
class AndroidSmsSender(private val context: Context) : SmsSender {

    override fun isAvailable(): Boolean = SmsReminderSender.isAvailable(context)

    override fun send(phoneNumber: String, message: String): SmsSendResult =
        when (val result = SmsReminderSender.send(context, phoneNumber, message)) {
            is SmsResult.Sent -> SmsSendResult.Sent
            is SmsResult.Failed -> SmsSendResult.Failed(result.reason)
        }
}
