package com.clinichost.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.clinichost.app.service.ClinicHostForegroundService
import com.clinichost.app.service.HotspotManager
import com.clinichost.app.service.HotspotState
import com.clinichost.app.service.NetworkUtils
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.hotspotAddress
import com.clinichost.app.service.systemHotspotAddress

/**
 * The hotspot in the simple (Arabic) dashboard: one button to start it, then two QR codes in the order staff
 * use them, first to join the network and then to open the system. Name and password can be chosen once,
 * behind a small link, so the main card stays a single button.
 */
@Composable
internal fun SimpleHotspotCard(
    hotspotStatus: HotspotState,
    status: ServerStatus,
    settings: ServerSettingsStore,
    onStart: () -> Unit,
    onStop: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var editing by remember { mutableStateOf(false) }
    val on = hotspotStatus as? HotspotState.On
    var customDenied by remember { mutableStateOf(settings.hotspotCustomDenied) }
    LaunchedEffect(on?.customDenied) {
        if (on?.customDenied == true && !customDenied) {
            settings.hotspotCustomDenied = true
            customDenied = true
        }
    }

    // The phone's own hotspot, turned on from Android's settings: noticed by its network interface while this
    // app's hotspot is off, so the server's QR codes still work on it.
    var systemAddress by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(on == null) {
        if (on != null) {
            systemAddress = null
            return@LaunchedEffect
        }
        while (true) {
            val found = NetworkUtils.systemHotspotAddress()
            if (found != systemAddress) {
                systemAddress = found
                ClinicHostForegroundService.refreshLanAddresses()
            }
            kotlinx.coroutines.delay(3_000)
        }
    }
    val systemOn = on == null && systemAddress != null
    val openPhoneSettings = {
        if (on != null) onStop()
        HotspotManager.openSystemHotspotSettings(context)
        Unit
    }

    val (stateText, stateColor) = when {
        systemOn -> "تعمل من إعدادات الهاتف" to Color(0xFF0F9D58)
        hotspotStatus is HotspotState.On -> "تعمل" to Color(0xFF0F9D58)
        hotspotStatus is HotspotState.Starting -> "جارٍ التشغيل…" to MaterialTheme.colorScheme.tertiary
        hotspotStatus is HotspotState.Failed -> "لم تعمل" to MaterialTheme.colorScheme.error
        else -> "متوقفة" to MaterialTheme.colorScheme.onSurfaceVariant
    }

    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                EmojiBadge("📶", Color(0xFFF5A623))
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text("شبكة العيادة (هوتسبوت)", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    Text(stateText, style = MaterialTheme.typography.bodySmall, color = stateColor, fontWeight = FontWeight.Bold)
                }
                when {
                    systemOn -> OutlinedButton(onClick = openPhoneSettings) { Text("الإعدادات") }
                    hotspotStatus is HotspotState.On -> OutlinedButton(onClick = onStop) { Text("إيقاف") }
                    hotspotStatus is HotspotState.Starting -> CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp)
                    else -> Button(onClick = onStart) { Text("تشغيل") }
                }
            }

            if (systemOn) {
                SystemHotspotSection(settings = settings, status = status, address = systemAddress!!)
            } else {
                when (hotspotStatus) {
                    is HotspotState.Off -> Text(
                        "لا يوجد واي فاي في العيادة؟ شغّل شبكة خاصة من هذا الجهاز لتتصل بها الهواتف والحواسيب مباشرةً. " +
                            "لا تشارك الإنترنت، فقط تربط الأجهزة بالخادم.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    is HotspotState.Starting -> Text("نجهّز الشبكة، لحظات…", style = MaterialTheme.typography.bodySmall)
                    is HotspotState.Failed -> Text(
                        "تعذّر تشغيل الشبكة: ${hotspotStatus.reason}\nتأكد من تشغيل الموقع (GPS) وإيقاف نقطة الاتصال العادية ثم أعد المحاولة.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error,
                    )
                    is HotspotState.On -> Unit
                }

                if (on != null) {
                    CopyableValue(on.ssid, label = "اسم الشبكة", arabic = true)
                    CopyableValue(on.password, label = "كلمة السر", arabic = true)
                    on.note?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.tertiary) }
                    if (on.customDenied) PhoneHotspotOffer(onOpen = openPhoneSettings)

                    val address = (status as? ServerStatus.Running)?.let { running ->
                        NetworkUtils.hotspotAddress()?.let { "http://$it:${running.port}" }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
                        QrStep(
                            modifier = Modifier.weight(1f),
                            number = "١",
                            title = "امسح للاتصال بالشبكة",
                            content = "WIFI:T:WPA;S:${wifiEscape(on.ssid)};P:${wifiEscape(on.password)};;",
                        )
                        if (address != null) {
                            QrStep(modifier = Modifier.weight(1f), number = "٢", title = "ثم امسح لفتح النظام", content = address)
                        } else {
                            Column(modifier = Modifier.weight(1f).padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                StepNumber("٢")
                                Text(
                                    "شغّل الخادم ليظهر رمز فتح النظام",
                                    style = MaterialTheme.typography.bodySmall,
                                    textAlign = TextAlign.Center,
                                )
                            }
                        }
                    }
                }

                if (on == null && customDenied && hotspotStatus !is HotspotState.Starting) {
                    PhoneHotspotOffer(onOpen = openPhoneSettings)
                } else if (HotspotManager.supportsCustomCredentials() && !customDenied) {
                    val idle = hotspotStatus is HotspotState.Off || hotspotStatus is HotspotState.Failed
                    if (!editing) {
                        TextButton(onClick = { editing = true }, enabled = idle) {
                            Text(if (idle) "تغيير اسم الشبكة وكلمة السر" else "أوقف الشبكة لتغيير الاسم وكلمة السر")
                        }
                    } else {
                        HotspotNameEditor(settings = settings, onDone = { editing = false })
                    }
                }
            }
        }
    }
}

/** Offer shown on phones that refuse a fixed hotspot name: set it once in the phone's own hotspot settings. */
@Composable
private fun PhoneHotspotOffer(onOpen: () -> Unit) {
    Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.secondaryContainer) {
        Column(modifier = Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                "تريد اسماً وكلمة سر ثابتين؟ شغّل نقطة الاتصال من إعدادات الهاتف وضع فيها الاسم وكلمة السر التي تريدها، " +
                    "ثم ارجع هنا: سيكتشفها التطبيق ويعمل الخادم عليها.",
                style = MaterialTheme.typography.bodySmall,
            )
            Button(onClick = onOpen, modifier = Modifier.fillMaxWidth()) { Text("فتح إعدادات نقطة الاتصال في الهاتف") }
        }
    }
}

/**
 * The phone's own hotspot is on. Apps can't read its name or password, so the user types them once (saved) to get
 * the "join the network" QR code; the "open the system" QR code uses the hotspot address found on the device.
 */
@Composable
private fun SystemHotspotSection(settings: ServerSettingsStore, status: ServerStatus, address: String) {
    var ssid by remember { mutableStateOf(settings.systemHotspotSsid ?: settings.hotspotSsid ?: "") }
    var password by remember { mutableStateOf(settings.systemHotspotPassword ?: settings.hotspotPassword ?: "") }
    var editing by remember { mutableStateOf(settings.systemHotspotSsid.isNullOrBlank()) }

    Text(
        "نقطة اتصال الهاتف تعمل والخادم متاح عليها. اتصل بها من الأجهزة الأخرى بالاسم وكلمة السر اللذين وضعتهما في إعدادات الهاتف.",
        style = MaterialTheme.typography.bodySmall,
    )
    if (editing) {
        Text(
            "اكتب هنا اسم الشبكة وكلمة السر كما وضعتهما في إعدادات الهاتف ليظهر رمز الاتصال بالشبكة.",
            style = MaterialTheme.typography.bodySmall,
        )
        OutlinedTextField(
            value = ssid,
            onValueChange = { ssid = it },
            label = { Text("اسم الشبكة") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = password,
            onValueChange = { password = it },
            label = { Text("كلمة السر") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Button(
            enabled = ssid.isNotBlank(),
            onClick = {
                settings.systemHotspotSsid = ssid.trim()
                settings.systemHotspotPassword = password.trim().takeIf { it.isNotEmpty() }
                ssid = ssid.trim()
                password = password.trim()
                editing = false
            },
        ) { Text("حفظ") }
    } else {
        CopyableValue(ssid, label = "اسم الشبكة", arabic = true)
        if (password.isNotEmpty()) CopyableValue(password, label = "كلمة السر", arabic = true)
        TextButton(onClick = { editing = true }) { Text("تعديل الاسم وكلمة السر") }
    }

    val systemUrl = (status as? ServerStatus.Running)?.let { "http://$address:${it.port}" }
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
        if (!editing && ssid.isNotBlank()) {
            val wifi = if (password.isEmpty()) {
                "WIFI:T:nopass;S:${wifiEscape(ssid)};;"
            } else {
                "WIFI:T:WPA;S:${wifiEscape(ssid)};P:${wifiEscape(password)};;"
            }
            QrStep(modifier = Modifier.weight(1f), number = "١", title = "امسح للاتصال بالشبكة", content = wifi)
        }
        if (systemUrl != null) {
            QrStep(modifier = Modifier.weight(1f), number = "٢", title = "ثم امسح لفتح النظام", content = systemUrl)
        } else {
            Column(modifier = Modifier.weight(1f).padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                StepNumber("٢")
                Text("شغّل الخادم ليظهر رمز فتح النظام", style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
            }
        }
    }
}

@Composable
private fun HotspotNameEditor(settings: ServerSettingsStore, onDone: () -> Unit) {
    var ssid by remember { mutableStateOf(settings.hotspotSsid ?: "") }
    var password by remember { mutableStateOf(settings.hotspotPassword ?: "") }
    val passwordOk = password.isEmpty() || password.trim().length in 8..63
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            "اتركهما فارغين ليختارهما أندرويد تلقائياً. بعض الأجهزة لا تسمح بتغييرهما، فيظهر الاسم الذي اختاره أندرويد.",
            style = MaterialTheme.typography.bodySmall,
        )
        OutlinedTextField(
            value = ssid,
            onValueChange = { ssid = it },
            label = { Text("اسم الشبكة") },
            placeholder = { Text("مثال: Azo-Clinic") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = password,
            onValueChange = { password = it },
            label = { Text("كلمة السر (8 أحرف على الأقل)") },
            singleLine = true,
            isError = !passwordOk,
            modifier = Modifier.fillMaxWidth(),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
                enabled = passwordOk,
                onClick = {
                    settings.hotspotSsid = ssid.trim().takeIf { it.isNotEmpty() }
                    settings.hotspotPassword = password.trim().takeIf { it.isNotEmpty() }
                    onDone()
                },
            ) { Text("حفظ") }
            TextButton(onClick = onDone) { Text("إلغاء") }
        }
    }
}

@Composable
private fun QrStep(modifier: Modifier, number: String, title: String, content: String) {
    Surface(modifier = modifier, shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
        Column(modifier = Modifier.padding(10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                StepNumber(number)
                Spacer(Modifier.width(6.dp))
                Text(title, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Bold)
            }
            Box(modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(Color.White).padding(6.dp)) {
                QrCode(content = content, sizeDp = 130)
            }
        }
    }
}

@Composable
private fun StepNumber(number: String) {
    Box(
        modifier = Modifier.size(22.dp).clip(RoundedCornerShape(11.dp)).background(MaterialTheme.colorScheme.primary),
        contentAlignment = Alignment.Center,
    ) {
        Text(number, color = MaterialTheme.colorScheme.onPrimary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
    }
}

/** A coloured rounded square with an emoji in it, the icon style of the simple dashboard's cards. */
@Composable
internal fun EmojiBadge(emoji: String, color: Color, size: Int = 40) {
    Box(
        modifier = Modifier.size(size.dp).clip(RoundedCornerShape((size / 4).dp)).background(color.copy(alpha = 0.18f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(emoji, fontSize = (size * 0.5).sp)
    }
}

/** Wi-Fi QR fields escape \ ; , : and " with a backslash. */
private fun wifiEscape(s: String) = s.replace(Regex("""([\\;,:"])"""), """\\$1""")
