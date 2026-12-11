package com.clinichost.app.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Button
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.SmsReminderSender
import com.clinicsystem.api.control.ServerPassword

/**
 * «التحكم عن بُعد»: the server password that protects the `/server-admin` web page, the page's address, and
 * starting/stopping the server by SMS from another phone (see SmsCommandReceiver).
 */
@Composable
fun RemoteControlCard(settings: ServerSettingsStore, status: ServerStatus) {
    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                EmojiBadge("🔐", Color(0xFF5856D6))
                Spacer(modifier = Modifier.width(12.dp))
                Text("التحكم عن بُعد وكلمة سر السيرفر", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            }
            RemoteControlSection(settings, status)
        }
    }
}

@Composable
fun RemoteControlSection(settings: ServerSettingsStore, status: ServerStatus) {
    val context = LocalContext.current

    // ---- web page + password ----
    val running = status as? ServerStatus.Running
    Text("صفحة إعدادات السيرفر", fontWeight = FontWeight.Bold)
    Text(
        "من أي جهاز في العيادة افتح العنوان التالي في المتصفح لتغيير إعدادات السيرفر أو إعادة تشغيله. تُطلب كلمة سر السيرفر.",
        style = MaterialTheme.typography.bodySmall,
    )
    if (running != null) {
        val host = running.lanAddresses.firstOrNull() ?: "127.0.0.1"
        CopyableValue(value = "http://$host:${running.port}/server-admin", arabic = true)
    } else {
        Text("شغّل الخادم ليظهر العنوان.", style = MaterialTheme.typography.bodySmall)
    }

    var passwordSet by remember { mutableStateOf(settings.serverPasswordHash != null) }
    var pw1 by remember { mutableStateOf("") }
    var pw2 by remember { mutableStateOf("") }
    var pwMessage by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    Text(if (passwordSet) "كلمة سر السيرفر: معيّنة ✓" else "كلمة سر السيرفر: غير معيّنة بعد", fontWeight = FontWeight.Bold)
    OutlinedTextField(
        value = pw1, onValueChange = { pw1 = it; pwMessage = null },
        label = { Text(if (passwordSet) "كلمة سر جديدة" else "كلمة السر") },
        singleLine = true, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(),
    )
    OutlinedTextField(
        value = pw2, onValueChange = { pw2 = it; pwMessage = null },
        label = { Text("تأكيد كلمة السر") },
        singleLine = true, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(),
    )
    Button(
        onClick = {
            val problem = ServerPassword.problem(pw1) ?: if (pw1 != pw2) "كلمتا السر غير متطابقتين." else null
            if (problem != null) {
                pwMessage = problem to false
            } else {
                settings.serverPasswordHash = ServerPassword.hash(pw1)
                passwordSet = true
                pw1 = ""; pw2 = ""
                pwMessage = "حُفظت كلمة سر السيرفر." to true
            }
        },
        modifier = Modifier.fillMaxWidth(),
    ) { Text(if (passwordSet) "تغيير كلمة السر" else "حفظ كلمة السر") }
    pwMessage?.let { (text, ok) ->
        Text(text, style = MaterialTheme.typography.bodySmall, color = if (ok) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
    }

    // ---- SMS ----
    Spacer(modifier = Modifier.padding(top = 4.dp))
    Text("تشغيل وإيقاف السيرفر برسالة SMS", fontWeight = FontWeight.Bold)
    val hasSim = SmsReminderSender.isAvailable(context)
    if (!hasSim) {
        Text("هذا الجهاز بلا شريحة اتصال، فلا يستقبل رسائل SMS.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
        return
    }
    fun granted(p: String) = ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED
    var enabled by remember { mutableStateOf(settings.smsControlEnabled) }
    var code by remember { mutableStateOf(settings.smsControlCode.orEmpty()) }
    var numbers by remember { mutableStateOf(settings.smsControlNumbers) }
    var smsMessage by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    var permsOk by remember { mutableStateOf(granted(Manifest.permission.RECEIVE_SMS) && granted(Manifest.permission.SEND_SMS)) }
    var batteryOk by remember { mutableStateOf(true) }
    LaunchedEffect(Unit) {
        batteryOk = (context.getSystemService(PowerManager::class.java))?.isIgnoringBatteryOptimizations(context.packageName) ?: true
    }
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { result ->
        permsOk = granted(Manifest.permission.RECEIVE_SMS) && granted(Manifest.permission.SEND_SMS)
        if (!permsOk) {
            smsMessage = ("لم يُمنح إذن الرسائل. إن لم تظهر نافذة الإذن: من معلومات التطبيق ← النقاط الثلاث ← «السماح بالإعدادات المقيّدة»، " +
                "ثم الأذونات ← الرسائل ← سماح.") to false
        }
    }

    Text(
        "من أي هاتف أرسل إلى رقم شريحة هذا الجهاز:\n" +
            "• تشغيل <الرمز>  ← يشغّل السيرفر\n" +
            "• إيقاف <الرمز>  ← يوقفه\n" +
            "• إعادة <الرمز>  ← يعيد تشغيله\n" +
            "• حالة <الرمز>  ← يرد برسالة فيها حالة السيرفر وعنوانه",
        style = MaterialTheme.typography.bodySmall,
    )
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Text("تفعيل التحكم برسائل SMS", modifier = Modifier.weight(1f))
        Switch(checked = enabled, onCheckedChange = { enabled = it; smsMessage = null })
    }
    OutlinedTextField(
        value = code, onValueChange = { code = it.trim(); smsMessage = null },
        label = { Text("الرمز السري (4 أحرف أو أرقام على الأقل)") },
        singleLine = true, modifier = Modifier.fillMaxWidth(),
    )
    OutlinedTextField(
        value = numbers, onValueChange = { numbers = it; smsMessage = null },
        label = { Text("الأرقام المسموح لها (اختياري، افصل بفاصلة)") },
        modifier = Modifier.fillMaxWidth(),
    )
    Button(
        onClick = {
            if (enabled && code.length < 4) {
                smsMessage = "الرمز 4 أحرف أو أرقام على الأقل." to false
                return@Button
            }
            settings.smsControlCode = code
            settings.smsControlNumbers = numbers
            settings.smsControlEnabled = enabled
            smsMessage = "حُفظ." to true
            if (enabled && !permsOk) {
                permissionLauncher.launch(arrayOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.SEND_SMS))
            }
        },
        modifier = Modifier.fillMaxWidth(),
    ) { Text("حفظ إعدادات الرسائل") }
    smsMessage?.let { (text, ok) ->
        Text(text, style = MaterialTheme.typography.bodySmall, color = if (ok) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
    }
    if (enabled && !permsOk) {
        OutlinedButton(
            onClick = { permissionLauncher.launch(arrayOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.SEND_SMS)) },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("منح إذن استقبال الرسائل") }
        OutlinedButton(
            onClick = {
                context.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("فتح معلومات التطبيق") }
    }
    if (enabled && !batteryOk) {
        Text(
            "لتشغيل السيرفر برسالة وهو متوقف، يجب أن يعمل التطبيق بدون قيود البطارية (زر «إصلاح» في بطاقة «إعدادات الطاقة»)، وإلا يرفض أندرويد التشغيل من الخلفية.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
    }
}
