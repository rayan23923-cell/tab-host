package com.clinichost.app.ui

import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.ServerSettingsStore
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus

/** Material's "content_copy" glyph, drawn here because only the core icon set is on the classpath. */
private val CopyIcon: ImageVector by lazy {
    ImageVector.Builder(name = "ContentCopy", defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(
            pathData = addPathNodes(
                "M16,1H4c-1.1,0 -2,0.9 -2,2v14h2V3h12V1zM19,5H8c-1.1,0 -2,0.9 -2,2v14c0,1.1 0.9,2 2,2h11c1.1,0 2,-0.9 2,-2V7" +
                    "c0,-1.1 -0.9,-2 -2,-2zM19,21H8V7h11v14z",
            ),
            fill = SolidColor(Color.Black),
        )
        .build()
}

/**
 * One value (a link, a name, a password) with a copy button beside it. The value itself is selectable too, and
 * always laid out left-to-right so an address reads correctly inside the Arabic dashboard.
 */
@Composable
fun CopyableValue(
    value: String,
    modifier: Modifier = Modifier,
    label: String? = null,
    arabic: Boolean = false,
    style: TextStyle = MaterialTheme.typography.bodyLarge,
) {
    val clipboard = LocalClipboardManager.current
    val context = LocalContext.current
    Row(modifier = modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(modifier = Modifier.weight(1f)) {
            if (label != null) Text(label, style = MaterialTheme.typography.bodySmall)
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                SelectionContainer {
                    Text(value, style = style, fontWeight = FontWeight.Bold, modifier = Modifier.fillMaxWidth())
                }
            }
        }
        IconButton(onClick = {
            clipboard.setText(AnnotatedString(value))
            Toast.makeText(context, if (arabic) "تم النسخ" else "Copied", Toast.LENGTH_SHORT).show()
        }) {
            Icon(
                CopyIcon,
                contentDescription = if (arabic) "نسخ" else "Copy",
                tint = LocalContentColor.current,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

/**
 * Every address devices can use to reach this server, each with a copy button: plain HTTP (no certificate),
 * the fixed name and the HTTPS links, and the one-time certificate setup page. Shown in both dashboards.
 */
@Composable
fun ServerLinksCard(status: ServerStatus, settings: ServerSettingsStore, arabic: Boolean) {
    val https by LocalHttps.status.collectAsState()
    fun t(ar: String, en: String) = if (arabic) ar else en
    val running = status as? ServerStatus.Running
    val lan = running?.lanAddresses.orEmpty()
    val port = running?.port ?: settings.port
    val ready = https as? LocalHttpsStatus.Ready
    val fixedName = ready?.name ?: if (settings.localHttpsEnabled) "${settings.localHostName}.local" else null

    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(t("عناوين الدخول", "Addresses"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)

            if (fixedName != null) {
                CopyableValue(fixedName, label = t("الاسم الثابت (DNS)", "Fixed name (DNS)"), arabic = arabic)
            }

            if (ready != null) {
                CopyableValue(ready.url, label = t("رابط آمن بالاسم (HTTPS)", "Secure link by name (HTTPS)"), arabic = arabic)
                ready.addressUrl?.let {
                    CopyableValue(it, label = t("رابط آمن بالرقم (HTTPS)", "Secure link by number (HTTPS)"), arabic = arabic)
                }
            } else {
                Text(
                    when (val st = https) {
                        LocalHttpsStatus.Off -> t("الرابط الآمن متوقف (يُفعّل من الوضع المتقدم).", "HTTPS is off (turn it on below).")
                        is LocalHttpsStatus.Working -> t("جارٍ تجهيز الرابط الآمن…", st.step + "…")
                        is LocalHttpsStatus.Problem -> t("مشكلة في الرابط الآمن: ", "HTTPS problem: ") + st.message
                        is LocalHttpsStatus.Ready -> ""
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = if (https is LocalHttpsStatus.Problem) MaterialTheme.colorScheme.error else LocalContentColor.current,
                )
            }

            HorizontalDivider()
            if (lan.isEmpty()) {
                Text(
                    if (running == null) t("شغّل الخادم لتظهر الروابط.", "Start the server to see its links.")
                    else t("اتصل بشبكة واي فاي أو شغّل الهوتسبوت لتظهر الروابط.", "Join Wi-Fi or start the hotspot to see its links."),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            lan.forEach { address ->
                CopyableValue(
                    "http://$address:$port",
                    label = t("رابط بدون شهادة (HTTP)", "Link without certificate (HTTP)"),
                    arabic = arabic,
                )
            }
            if (ready?.needsCaInstall == true) {
                lan.firstOrNull()?.let { address ->
                    CopyableValue(
                        "http://$address:$port/https-setup",
                        label = t("صفحة تثبيت الشهادة (مرة واحدة لكل جهاز)", "Certificate setup page (once per device)"),
                        arabic = arabic,
                    )
                }
            }
        }
    }
}
