package com.clinichost.app.ui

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
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.ServerSettingsStore
import com.clinicsystem.api.push.NtfyPush
import com.clinicsystem.api.push.NtfySettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun NtfyCard(settings: ServerSettingsStore) {
    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                EmojiBadge("🔔", Color(0xFF338574))
                Spacer(modifier = Modifier.width(12.dp))
                Text("إشعارات الهواتف (ntfy)", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            }
            NtfySection(settings)
        }
    }
}

/** Turns on sending the clinic's notifications to phones through ntfy, and shows how to subscribe to the topic. */
@Composable
fun NtfySection(settings: ServerSettingsStore) {
    val scope = rememberCoroutineScope()
    var saved by remember { mutableStateOf(settings.ntfy) }
    var advanced by remember { mutableStateOf(false) }
    var server by remember { mutableStateOf(saved.server) }
    var token by remember { mutableStateOf(saved.token.orEmpty()) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<Pair<String, Boolean>?>(null) }

    fun save(next: NtfySettings) {
        settings.ntfy = next
        saved = settings.ntfy
        message = null
    }

    Text(
        "تصل إشعارات العيادة (طلبات التحليل والأشعة والوصفات، النتائج الجاهزة، الرسائل) إلى الهواتف حتى خارج العيادة والتطبيق مغلق. " +
            "يحتاج هذا الجهاز إلى إنترنت.",
        style = MaterialTheme.typography.bodySmall,
    )
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Text("إرسال الإشعارات عبر ntfy", modifier = Modifier.weight(1f))
        Switch(checked = saved.enabled, onCheckedChange = { save(saved.copy(enabled = it)) })
    }
    if (saved.enabled) {
        Text("على كل هاتف: ثبّت تطبيق ntfy المجاني (أندرويد أو آيفون)، اضغط + واكتب اسم القناة:", style = MaterialTheme.typography.bodySmall)
        CopyableValue(value = saved.topic, arabic = true)
        Text("أو امسح الرمز لفتح القناة في متصفح أي جهاز:", style = MaterialTheme.typography.bodySmall)
        QrCode("${saved.server.trimEnd('/')}/${saved.topic}", sizeDp = 160)
        Text(
            "اسم القناة سرّي: كل من يعرفه يقرأ الإشعارات، فأعطه للموظفين فقط.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.weight(1f)) {
                Text("إظهار أسماء المرضى في الإشعار")
                Text("عند الإيقاف يصل العنوان فقط، مثل «طلب تحليل جديد».", style = MaterialTheme.typography.bodySmall)
            }
            Switch(checked = saved.includeDetails, onCheckedChange = { save(saved.copy(includeDetails = it)) })
        }
        Button(
            enabled = !busy,
            onClick = {
                busy = true
                message = null
                val current = saved
                scope.launch {
                    val result = withContext(Dispatchers.IO) { runCatching { NtfyPush.sendTest(current) } }
                    busy = false
                    message = result.fold(
                        { "أُرسل الإشعار. يجب أن يظهر الآن على الهواتف المشتركة في القناة." to true },
                        { (it.message ?: "تعذّر الإرسال.") to false },
                    )
                }
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text(if (busy) "جاري الإرسال..." else "إرسال إشعار تجريبي") }
        TextButton(onClick = { advanced = !advanced }) { Text(if (advanced) "إخفاء الخيارات المتقدمة" else "خيارات متقدمة") }
        if (advanced) {
            OutlinedButton(
                onClick = {
                    save(saved.copy(topic = ""))
                    message = "تغيّر اسم القناة. اشترك في الاسم الجديد على كل هاتف." to true
                },
                modifier = Modifier.fillMaxWidth(),
            ) { Text("توليد اسم قناة جديد") }
            OutlinedTextField(
                value = server, onValueChange = { server = it.trim(); message = null },
                label = { Text("سيرفر ntfy") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = token, onValueChange = { token = it.trim(); message = null },
                label = { Text("رمز الدخول (اختياري)") }, singleLine = true,
                visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(),
            )
            OutlinedButton(
                onClick = {
                    runCatching { saved.withChanges(mapOf(NtfySettings.KEY_SERVER to server, NtfySettings.KEY_TOKEN to token)) }
                        .onSuccess { save(it); server = saved.server; message = "حُفظ." to true }
                        .onFailure { message = it.message.orEmpty() to false }
                },
                modifier = Modifier.fillMaxWidth(),
            ) { Text("حفظ السيرفر والرمز") }
        }
    }
    message?.let { (text, ok) ->
        Text(text, style = MaterialTheme.typography.bodySmall, color = if (ok) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
    }
}
