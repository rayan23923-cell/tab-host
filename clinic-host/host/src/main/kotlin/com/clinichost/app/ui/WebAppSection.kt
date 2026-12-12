package com.clinichost.app.ui

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.ClinicCertificate
import com.clinichost.app.service.WebAppShortcut
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/**
 * The web app on this device: its home-screen icon, the clinic's certificate (offline HTTPS mode)
 * and the link the icon opens. Folds to one line once the icon is there and nothing is missing.
 */
@Composable
fun WebAppSection() {
    val context = LocalContext.current
    val https by LocalHttps.status.collectAsState()
    var pinned by remember { mutableStateOf(WebAppShortcut.isPinned(context)) }
    var trusted by remember { mutableStateOf<Boolean?>(null) }
    var url by remember { mutableStateOf<String?>(null) }
    var savedFile by remember { mutableStateOf(false) }
    var expanded by remember { mutableStateOf(false) }

    // Picks up the icon being added and the certificate being installed (both happen in Android's own screens).
    LaunchedEffect(https) {
        while (true) {
            pinned = WebAppShortcut.isPinned(context)
            trusted = withContext(Dispatchers.IO) { ClinicCertificate.isTrusted() }
            url = withContext(Dispatchers.IO) { WebAppShortcut.bestUrl(context) }
            delay(3_000)
        }
    }

    val ready = https as? LocalHttpsStatus.Ready
    val needsCertificate = ready?.needsCaInstall == true && trusted == false
    val allSet = pinned && !needsCertificate

    ElevatedCard(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.elevatedCardColors(
            containerColor = if (allSet) MaterialTheme.colorScheme.surfaceVariant else MaterialTheme.colorScheme.secondaryContainer,
        ),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    if (allSet) "تطبيق الويب جاهز على هذا الجهاز" else "تطبيق الويب على هذا الجهاز",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = { context.startActivity(Intent(context, WebAppLauncherActivity::class.java)) }) {
                    Text("فتح")
                }
                if (allSet) {
                    TextButton(onClick = { expanded = !expanded }) { Text(if (expanded) "إخفاء" else "التفاصيل") }
                }
            }
            if (allSet && !expanded) return@Column

            url?.let { Text("يفتح: $it", style = MaterialTheme.typography.bodySmall) }

            if (pinned) {
                Text("✓ أيقونة «العيادة ويب» موجودة على الشاشة الرئيسية.", style = MaterialTheme.typography.bodySmall)
            } else if (WebAppShortcut.canPin(context)) {
                Text(
                    "أضف أيقونة «العيادة ويب» إلى الشاشة الرئيسية، فتفتح النظام بالمتصفح مباشرة. سيسألك أندرويد «إضافة» مرة واحدة.",
                    style = MaterialTheme.typography.bodySmall,
                )
                Button(onClick = { pinned = WebAppShortcut.requestPin(context) && WebAppShortcut.isPinned(context) }, modifier = Modifier.fillMaxWidth()) {
                    Text("إضافة أيقونة تطبيق الويب")
                }
            } else {
                Text(
                    "الشاشة الرئيسية لهذا الجهاز لا تقبل أيقونات من التطبيقات. اضغط مطولاً على أيقونة السيرفر واسحب «العيادة ويب» منها.",
                    style = MaterialTheme.typography.bodySmall,
                )
            }

            if (ready?.needsCaInstall == true) {
                if (trusted == true) {
                    Text("✓ شهادة العيادة مثبتة، فيفتح الرابط الثابت ${ready.name} بأمان.", style = MaterialTheme.typography.bodySmall)
                } else {
                    Text(
                        "ليفتح الرابط الثابت ${ready.name} بدل عنوان هذا الجهاز، ثبّت شهادة العيادة مرة واحدة.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    Button(
                        onClick = {
                            val ca = ClinicCertificate.current() ?: return@Button
                            val screen = ClinicCertificate.installIntent(ca)
                            if (screen != null) {
                                runCatching { context.startActivity(screen) }
                            } else {
                                savedFile = ClinicCertificate.saveToDownloads(context, ca)
                                try {
                                    context.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
                                } catch (_: ActivityNotFoundException) {
                                    context.startActivity(Intent(Settings.ACTION_SETTINGS))
                                }
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) { Text("تثبيت شهادة العيادة") }
                    if (!ClinicCertificate.installScreenWorks) {
                        Text(
                            (if (savedFile) "حُفظ الملف ${ClinicCertificate.FILE_NAME} في التنزيلات. " else "") +
                                "أندرويد 11 وما بعده يثبّت الشهادة من الإعدادات فقط: الأمان ← التشفير وبيانات الاعتماد ← " +
                                "تثبيت شهادة ← شهادة CA، ثم اختر ${ClinicCertificate.FILE_NAME} من التنزيلات.",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    OutlinedButton(onClick = { savedFile = ClinicCertificate.current()?.let { ClinicCertificate.saveToDownloads(context, it) } == true }) {
                        Text(if (savedFile) "✓ الملف في التنزيلات" else "حفظ ملف الشهادة في التنزيلات")
                    }
                }
            }
        }
    }
}
