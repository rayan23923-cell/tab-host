package com.clinichost.app.service

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log

/**
 * Remote control by SMS: from an allowed phone, «تشغيل <الرمز>» starts the server, «إيقاف <الرمز>» stops it,
 * «إعادة <الرمز>» restarts it and «حالة <الرمز>» answers with its state and address. Anything else, or a wrong
 * code, is ignored without a reply (so the number does not reveal that it runs a server).
 *
 * Works while the app is closed (a manifest receiver), but not after a "Force stop" from Android's settings.
 * Starting the server from the background needs this app exempt from battery optimisation on Android 12+;
 * otherwise Android refuses and the sender is told so.
 */
class SmsCommandReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val app = context.applicationContext
        val settings = runCatching { ServerSettingsStore(app) }.getOrNull() ?: return
        if (!settings.smsControlEnabled) return
        val messages = runCatching { Telephony.Sms.Intents.getMessagesFromIntent(intent) }.getOrNull().orEmpty()
        if (messages.isEmpty()) return
        val sender = messages.first().originatingAddress
        val body = messages.joinToString("") { it.messageBody.orEmpty() }
        val command = SmsCommandParser.parse(body, settings.smsControlCode) ?: return
        if (!SmsCommandParser.senderAllowed(sender, settings.smsControlNumbers)) {
            Log.w(TAG, "SMS command from a number that is not allowed")
            return
        }
        Log.i(TAG, "SMS command $command")
        val reply = when (command) {
            SmsCommand.START -> start(app)
            SmsCommand.STOP -> {
                ClinicHostForegroundService.stop(app)
                "Azo: أُوقف السيرفر."
            }
            SmsCommand.RESTART -> {
                if (ClinicHostForegroundService.statusFlow.value is ServerStatus.Running) {
                    ClinicHostForegroundService.restart(app)
                    "Azo: يُعاد تشغيل السيرفر، يعود خلال دقيقة."
                } else {
                    start(app)
                }
            }
            SmsCommand.STATUS -> statusText()
        }
        if (sender != null) SmsReminderSender.send(app, sender, reply)
    }

    private fun start(context: Context): String = try {
        if (ClinicHostForegroundService.statusFlow.value is ServerStatus.Running) {
            "Azo: السيرفر يعمل مسبقاً. " + statusText()
        } else {
            ClinicHostForegroundService.start(context)
            "Azo: بدأ تشغيل السيرفر. أرسل «حالة» مع الرمز بعد دقيقة للتأكد."
        }
    } catch (e: Exception) {
        // Android 12+: ForegroundServiceStartNotAllowedException while the app is not exempt from battery optimisation.
        Log.w(TAG, "Could not start the server from SMS", e)
        "Azo: رفض أندرويد تشغيل السيرفر من الخلفية. افتح تطبيق السيرفر مرة واحدة واسمح له بالعمل بدون قيود البطارية."
    }

    private fun statusText(): String = when (val st = ClinicHostForegroundService.statusFlow.value) {
        is ServerStatus.Running -> "Azo: السيرفر يعمل" + (st.lanAddresses.firstOrNull()?.let { " على http://$it:${st.port}" } ?: "") + "."
        is ServerStatus.Starting -> "Azo: السيرفر قيد التشغيل."
        is ServerStatus.Failed -> "Azo: فشل تشغيل السيرفر: ${st.message.take(80)}"
        ServerStatus.Stopped -> "Azo: السيرفر متوقف."
    }

    companion object {
        private const val TAG = "SmsCommandReceiver"
    }
}
