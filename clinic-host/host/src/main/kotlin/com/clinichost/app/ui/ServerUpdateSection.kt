package com.clinichost.app.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clinichost.app.update.ServerUpdater
import kotlinx.coroutines.launch
import java.text.DateFormat
import java.util.Date

/** «تحديث السيرفر»: only in the standalone server app (see [ServerUpdater]). */
@Composable
fun ServerUpdateSection() {
    val context = LocalContext.current
    if (!ServerUpdater.isStandalone(context)) return
    val scope = rememberCoroutineScope()
    val state by ServerUpdater.stateFlow.collectAsState()
    var auto by remember { mutableStateOf(with(ServerUpdater) { context.autoUpdate }) }
    var hour by remember { mutableIntStateOf(with(ServerUpdater) { context.updateHour }) }
    var atOnce by remember { mutableStateOf(with(ServerUpdater) { context.updateAtOnce }) }
    val lastCheck = with(ServerUpdater) { context.lastCheck }

    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("تحديث السيرفر", fontWeight = FontWeight.Bold)
            Text("النسخة الحالية: ${ServerUpdater.currentVersionName(context)}", style = MaterialTheme.typography.bodyMedium)
            Text(
                "للسيرفر إصدارات مستقلة عن تطبيق العيادة. قبل كل تحديث تُحفظ نسخة احتياطية من البيانات، ثم يتوقف الخادم دقيقة ويعود بالنسخة الجديدة.",
                style = MaterialTheme.typography.bodySmall,
            )
            val available = when (val s = state) {
                is ServerUpdater.State.Available -> s.info
                is ServerUpdater.State.Ready -> s.info
                is ServerUpdater.State.Failed -> s.info
                else -> null
            }
            val (text, color) = when (val s = state) {
                is ServerUpdater.State.Idle -> (if (lastCheck > 0) "آخر بحث: " + DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(lastCheck)) else "لم يُبحث عن تحديث بعد") to MaterialTheme.colorScheme.onSurfaceVariant
                is ServerUpdater.State.Checking -> "جاري البحث عن تحديث…" to MaterialTheme.colorScheme.onSurfaceVariant
                is ServerUpdater.State.UpToDate -> "السيرفر على آخر نسخة" to MaterialTheme.colorScheme.primary
                is ServerUpdater.State.Available -> "تحديث جديد متوفر: ${s.info.versionName}" to MaterialTheme.colorScheme.tertiary
                is ServerUpdater.State.Downloading -> "جاري تنزيل ${s.info.versionName}… ${if (s.percent >= 0) "${s.percent}%" else ""}" to MaterialTheme.colorScheme.tertiary
                is ServerUpdater.State.Ready -> "التحديث ${s.info.versionName} جاهز للتثبيت" to MaterialTheme.colorScheme.tertiary
                is ServerUpdater.State.Installing -> "جاري التثبيت… وافق على رسالة أندرويد إن ظهرت" to MaterialTheme.colorScheme.tertiary
                is ServerUpdater.State.Failed -> s.message to MaterialTheme.colorScheme.error
            }
            Text(text, color = color, fontWeight = FontWeight.Bold)
            val s = state
            if (s is ServerUpdater.State.Downloading) {
                if (s.percent >= 0) LinearProgressIndicator(progress = { s.percent / 100f }, modifier = Modifier.fillMaxWidth())
                else LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
            }
            if (available != null && available.notesAr.isNotBlank()) {
                Text("الجديد:\n" + available.notesAr, style = MaterialTheme.typography.bodySmall)
            }
            val busy = s is ServerUpdater.State.Checking || s is ServerUpdater.State.Downloading || s is ServerUpdater.State.Installing
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (available != null) {
                    Button(enabled = !busy, onClick = { scope.launch { ServerUpdater.install(context, available) } }) { Text("تحديث الآن") }
                }
                OutlinedButton(enabled = !busy, onClick = { scope.launch { runCatching { ServerUpdater.check(context) } } }) { Text("البحث عن تحديث") }
            }
            TextButton(onClick = {
                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(ServerUpdater.RELEASES_PAGE))) }
            }) { Text("كل الإصدارات") }

            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.weight(1f)) {
                    Text("تحديث تلقائي")
                    Text("يبحث كل 6 ساعات وينزّل التحديث فور صدوره", style = MaterialTheme.typography.bodySmall)
                }
                Switch(checked = auto, onCheckedChange = { auto = it; with(ServerUpdater) { context.autoUpdate = it } })
            }
            if (auto) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("ساعة التثبيت: ${"%02d".format(hour)}:00")
                        Text("ليلاً حتى لا يتوقف العمل أثناء الدوام", style = MaterialTheme.typography.bodySmall)
                    }
                    TextButton(onClick = { hour = (hour + 23) % 24; with(ServerUpdater) { context.updateHour = hour } }) { Text("−") }
                    TextButton(onClick = { hour = (hour + 1) % 24; with(ServerUpdater) { context.updateHour = hour } }) { Text("+") }
                }
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("تثبيت فور التنزيل")
                        Text("يتوقف الخادم دقيقة ولو أثناء الدوام", style = MaterialTheme.typography.bodySmall)
                    }
                    Switch(checked = atOnce, onCheckedChange = { atOnce = it; with(ServerUpdater) { context.updateAtOnce = it } })
                }
            }
        }
    }
}
