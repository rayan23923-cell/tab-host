package com.clinichost.app.ui

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.ServerMove
import com.clinichost.app.update.ServerUpdater
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The move of the server out of the clinic app (see [ServerMove]), on both sides:
 * inside the clinic app it offers to install the standalone server app and hand the server over;
 * in the standalone app it takes the server over when the clinic app on this device still has one.
 */
@Composable
fun ServerMoveSection(autoMove: Boolean) {
    val context = LocalContext.current
    if (ServerMove.isBundled(context)) BundledMoveCard() else StandaloneImportCard(autoMove)
}

/** Shown instead of the dashboard inside the clinic app once its server has moved out. */
@Composable
fun MovedAwayScreen() {
    val context = LocalContext.current
    Column(
        modifier = Modifier.fillMaxSize().padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("انتقل السيرفر إلى تطبيقه المستقل", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            "سيرفر العيادة يعمل الآن من تطبيق «Clinic Host» المستقل، وله تحديثاته الخاصة. " +
                "هذه النسخة داخل تطبيق العيادة لم تعد تعمل، وتختفي مع تحديث تطبيق العيادة القادم.",
            style = MaterialTheme.typography.bodyMedium,
        )
        Button(onClick = { ServerMove.openStandalone(context, move = false) }, modifier = Modifier.fillMaxWidth()) {
            Text("افتح تطبيق السيرفر")
        }
    }
}

@Composable
private fun BundledMoveCard() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var installed by remember { mutableStateOf(ServerMove.isInstalled(context, ServerMove.STANDALONE_PACKAGE)) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val update by ServerUpdater.stateFlow.collectAsState()

    // Picks up the install finishing (Android's own prompt sits on top of this screen meanwhile).
    LaunchedEffect(Unit) {
        while (true) {
            installed = ServerMove.isInstalled(context, ServerMove.STANDALONE_PACKAGE)
            delay(2_000)
        }
    }

    ElevatedCard(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.elevatedCardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("السيرفر صار تطبيقاً مستقلاً", fontWeight = FontWeight.Bold)
            Text(
                "انقل السيرفر مرة واحدة إلى تطبيق «Clinic Host»: تنتقل كل البيانات والصور والإعدادات وكلمات المرور كما هي، " +
                    "ويتوقف السيرفر ثوانيَ فقط ويعود على نفس العنوان. بعدها يتحدّث السيرفر وحده، وتطبيق العيادة وحده.",
                style = MaterialTheme.typography.bodySmall,
            )
            if (busy && update is ServerUpdater.State.Downloading) {
                val pct = (update as ServerUpdater.State.Downloading).percent
                Text("تنزيل تطبيق السيرفر… ${if (pct >= 0) "$pct%" else ""}", style = MaterialTheme.typography.bodySmall)
                LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
            }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
            if (installed) {
                Button(
                    onClick = {
                        if (!ServerMove.openStandalone(context, move = true)) error = "تعذّر فتح تطبيق السيرفر."
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("افتح تطبيق السيرفر وانقل السيرفر إليه") }
            } else {
                Button(
                    enabled = !busy,
                    onClick = {
                        error = null
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
                            // Android asks once to let this app install apps; press the button again after.
                            runCatching {
                                context.startActivity(
                                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                )
                            }
                            error = "اسمح لتطبيق العيادة بتثبيت التطبيقات، ثم اضغط الزر مرة أخرى."
                        } else {
                            busy = true
                            scope.launch {
                                ServerMove.installStandalone(context).onFailure {
                                    error = "تعذّر تثبيت تطبيق السيرفر: ${it.message ?: it.javaClass.simpleName}"
                                }
                                busy = false
                            }
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(if (busy) "جارٍ التحضير…" else "ثبّت تطبيق السيرفر") }
            }
        }
    }
}

@Composable
private fun StandaloneImportCard(autoMove: Boolean) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var source by remember { mutableStateOf<ServerMove.Source?>(null) }
    var checked by remember { mutableStateOf(false) }
    var step by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf(false) }

    fun runMove() {
        if (step != null) return
        error = null
        step = "بدء النقل…"
        scope.launch {
            val result = ServerMove.importFromClinicApp(context) { s -> scope.launch { step = s } }
            step = null
            result.onSuccess {
                done = true
                source = null
                // The screen reads its settings once; show the moved-in ones.
                delay(1_500)
                (context as? Activity)?.recreate()
            }.onFailure { error = "لم يكتمل النقل، والسيرفر في تطبيق العيادة كما كان: ${it.message ?: it.javaClass.simpleName}" }
        }
    }

    LaunchedEffect(autoMove) {
        val s = withContext(Dispatchers.IO) { ServerMove.source(context) }
        source = s?.takeIf { it.hasData && !it.moved }
        checked = true
        // Opened from the clinic app's "move" button: go at once when this app holds no data of its own.
        if (autoMove && source != null && !ServerMove.hasServerData(context)) runMove()
    }

    if (done) {
        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Text(
                "تم النقل. السيرفر يعمل الآن من هذا التطبيق ببيانات العيادة كلها.",
                modifier = Modifier.padding(16.dp),
                fontWeight = FontWeight.Bold,
            )
        }
        return
    }
    val src = source
    if (!checked || src == null) return

    ElevatedCard(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.elevatedCardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("انقل السيرفر من تطبيق العيادة", fontWeight = FontWeight.Bold)
            Text(
                "تطبيق العيادة على هذا الجهاز ما زال يحمل سيرفر العيادة" +
                    (if (src.running) " وهو يعمل الآن" else "") +
                    ". انقله إلى هذا التطبيق ليعمل مستقلاً بتحديثاته الخاصة: تنتقل البيانات والصور والإعدادات كما هي، ويعود على نفس العنوان.",
                style = MaterialTheme.typography.bodySmall,
            )
            if (ServerMove.hasServerData(context)) {
                Text(
                    "في هذا التطبيق بيانات سابقة: ستُحفظ منها نسخة احتياطية أولاً، ثم تحل محلها بيانات تطبيق العيادة.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            step?.let {
                Text(it, style = MaterialTheme.typography.bodySmall)
                LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
            }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
            Button(enabled = step == null, onClick = { runMove() }, modifier = Modifier.fillMaxWidth()) {
                Text("انقل السيرفر الآن")
            }
        }
    }
}
