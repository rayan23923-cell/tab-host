package com.clinichost.app.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.clinichost.app.service.UsbPrinterTransport
import com.clinicsystem.api.printing.PrintCenter
import com.clinicsystem.api.printing.PrintService
import com.clinicsystem.api.printing.ROLE_DOCUMENT
import com.clinicsystem.api.printing.ROLE_RECEIPT
import com.clinicsystem.api.printing.ServerPrinter
import com.clinicsystem.core.printing.DiscoveredPrinter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val Green = Color(0xFF0F9D58)

/** Emoji, colour and one-line hint for each way a printer can be reached. */
private data class KindLook(val emoji: String, val color: Color, val hintAr: String, val hintEn: String)

private fun kindLook(kind: String) = when (kind) {
    "bluetooth" -> KindLook("📲", Color(0xFF2962FF), "طابعة إيصالات لاسلكية. اقرنها أولاً من إعدادات البلوتوث.", "Wireless receipt printer. Pair it in Bluetooth settings first.")
    "usb" -> KindLook("🔌", Color(0xFF6D4C41), "طابعة موصولة بكابل USB (عبر وصلة OTG).", "Printer on a USB cable (through an OTG adapter).")
    "network" -> KindLook("📡", Color(0xFF00897B), "طابعة على نفس شبكة الواي فاي أو الكابل.", "Printer on the same Wi-Fi or wired network.")
    else -> KindLook("🖨️", Color(0xFF546E7A), "", "")
}

/**
 * The printers this server prints on for the browser version of the app (and any device that chooses "print
 * through the server"). Shown in both the simple and the advanced dashboard: two slots at the top say at a glance
 * where receipts and documents go, then one card per printer with its own test button and result.
 */
@Composable
internal fun PrintersSection(arabic: Boolean) {
    fun t(ar: String, en: String) = if (arabic) ar else en
    val scope = rememberCoroutineScope()
    val service = PrintCenter.service
    var version by remember { mutableIntStateOf(0) }
    var adding by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<ServerPrinter?>(null) }
    // Per printer: the last test result (ok, text) and whether a test is printing now.
    val testState = remember { mutableStateMapOf<String, Pair<Boolean, String>?>() }
    val testing = remember { mutableStateMapOf<String, Boolean>() }

    DisposableEffect(service) {
        val listener: () -> Unit = { version++ }
        service?.addListener(listener)
        onDispose { service?.removeListener(listener) }
    }

    if (service == null) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("⏸", fontSize = 20.sp)
            Spacer(Modifier.width(8.dp))
            Text(t("شغّل الخادم أولاً لإعداد الطابعات.", "Start the server to set up printers."), style = MaterialTheme.typography.bodyMedium)
        }
        return
    }
    val settings = remember(version) { service.settings() }
    val jobs = remember(version) { service.recentJobs() }

    fun testPrint(p: ServerPrinter) {
        testing[p.id] = true
        testState[p.id] = null
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { service.testPrint(p.id, "host") } }
            testing[p.id] = false
            testState[p.id] = result.fold(
                { rec -> if (rec.ok) true to t("خرجت صفحة التجربة؟ إذن الطابعة جاهزة.", "Did the test page come out? Then it's ready.") else false to (rec.message ?: t("فشلت الطباعة", "Print failed")) },
                { false to (it.message ?: t("فشلت الطباعة", "Print failed")) },
            )
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            t(
                "نسخة الويب والأجهزة الأخرى ترسل طبعاتها إلى هنا، فيطبعها هذا الجهاز على طابعته.",
                "The web version and other devices send their prints here, and this device prints them.",
            ),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )

        // Where each kind of print goes, at a glance.
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
            val receipt = settings.printers.firstOrNull { it.id == settings.defaultReceiptId }
            val document = settings.printers.firstOrNull { it.id == settings.defaultDocumentId }
            DefaultSlot(Modifier.weight(1f), "🧾", t("الإيصالات", "Receipts"), receipt?.name, t("لم تُحدَّد", "Not set"))
            DefaultSlot(Modifier.weight(1f), "📄", t("المستندات A4/A5", "A4/A5 documents"), document?.name, t("لم تُحدَّد", "Not set"))
        }

        if (settings.printers.isEmpty()) {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text("🖨️", fontSize = 40.sp)
                    Text(t("لا توجد طابعات بعد", "No printers yet"), fontWeight = FontWeight.Bold)
                    Text(
                        t("أضف طابعة في ثلاث خطوات: طريقة الاتصال، ثم اختيارها، ثم نوع الورق.", "Add one in three steps: connection, pick it, paper."),
                        style = MaterialTheme.typography.bodySmall,
                        textAlign = TextAlign.Center,
                    )
                }
            }
        }

        settings.printers.forEach { p ->
            PrinterCard(
                printer = p,
                arabic = arabic,
                service = service,
                isDefault = p.id == settings.defaultReceiptId || p.id == settings.defaultDocumentId,
                testing = testing[p.id] == true,
                result = testState[p.id],
                onTest = { testPrint(p) },
                onMakeDefault = { service.setDefault(p.role, p.id) },
                onRemove = { removing = p },
            )
        }

        Button(onClick = { adding = true }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text("＋  " + t("إضافة طابعة", "Add printer"), fontWeight = FontWeight.Bold)
        }

        if (jobs.isNotEmpty()) {
            Text(t("آخر الطبعات", "Recent prints"), fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 4.dp))
            Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f), modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    jobs.take(5).forEach { j ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier.size(8.dp).clip(RoundedCornerShape(4.dp))
                                    .background(if (j.ok) Green else MaterialTheme.colorScheme.error),
                            )
                            Spacer(Modifier.width(8.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text("${j.title} · ${j.printerName}", style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                j.message?.takeIf { !j.ok }?.let {
                                    Text(it, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.error, maxLines = 2)
                                }
                            }
                            Text(j.at.takeLast(8).take(5), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }

    removing?.let { p ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text(t("حذف ${p.name}؟", "Remove ${p.name}?")) },
            text = { Text(t("لن تُرسَل إليها الطبعات بعد الآن. يمكنك إضافتها مجدداً في أي وقت.", "Prints will no longer go to it. You can add it again any time.")) },
            confirmButton = {
                TextButton(onClick = { service.deletePrinter(p.id); removing = null }) {
                    Text(t("حذف", "Remove"), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { removing = null }) { Text(t("إلغاء", "Cancel")) } },
        )
    }

    if (adding) {
        AddPrinterWizard(
            arabic = arabic,
            onDismiss = { adding = false },
            onTest = { testPrint(it) },
        )
    }
}

@Composable
private fun DefaultSlot(modifier: Modifier, emoji: String, title: String, printer: String?, empty: String) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(14.dp),
        color = if (printer != null) Green.copy(alpha = 0.10f) else MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f),
        border = BorderStroke(1.dp, if (printer != null) Green.copy(alpha = 0.35f) else MaterialTheme.colorScheme.outlineVariant),
    ) {
        Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(emoji, fontSize = 22.sp)
            Spacer(Modifier.width(8.dp))
            Column {
                Text(title, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(
                    printer ?: empty,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Bold,
                    color = if (printer != null) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
private fun PrinterCard(
    printer: ServerPrinter,
    arabic: Boolean,
    service: PrintService,
    isDefault: Boolean,
    testing: Boolean,
    result: Pair<Boolean, String>?,
    onTest: () -> Unit,
    onMakeDefault: () -> Unit,
    onRemove: () -> Unit,
) {
    fun t(ar: String, en: String) = if (arabic) ar else en
    val look = kindLook(printer.kind)
    val kindText = service.transport(printer.kind)?.let { if (arabic) it.labelAr else it.labelEn } ?: printer.kind
    val roleText = if (printer.role == ROLE_DOCUMENT) t("مستندات A4/A5", "A4/A5 documents") else t("إيصالات ${printer.paperWidth} مم", "${printer.paperWidth} mm receipts")

    Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, if (isDefault) Green.copy(alpha = 0.45f) else MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                EmojiBadge(look.emoji, look.color, size = 44)
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            printer.name,
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false),
                        )
                        if (isDefault) {
                            Spacer(Modifier.width(6.dp))
                            Pill(t("الأساسية", "Default"), Green)
                        }
                    }
                    Text("$roleText · $kindText", style = MaterialTheme.typography.bodySmall)
                    Text(printer.address, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                FilledTonalButton(onClick = onTest, enabled = !testing) {
                    if (testing) {
                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(8.dp))
                        Text(t("جارٍ الطباعة…", "Printing…"))
                    } else {
                        Text(t("طباعة تجربة", "Test print"))
                    }
                }
                if (!isDefault) {
                    TextButton(onClick = onMakeDefault) { Text(t("اجعلها الأساسية", "Make default")) }
                }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = onRemove) { Text(t("حذف", "Remove"), color = MaterialTheme.colorScheme.error) }
            }

            result?.let { (ok, text) ->
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = (if (ok) Green else MaterialTheme.colorScheme.error).copy(alpha = 0.10f),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(
                        (if (ok) "✓ " else "✗ ") + text,
                        modifier = Modifier.padding(10.dp),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (ok) Green else MaterialTheme.colorScheme.error,
                    )
                }
            }
        }
    }
}

@Composable
private fun Pill(text: String, color: Color) {
    Box(
        modifier = Modifier.clip(RoundedCornerShape(50)).background(color.copy(alpha = 0.15f)).padding(horizontal = 8.dp, vertical = 2.dp),
    ) {
        Text(text, style = MaterialTheme.typography.labelSmall, color = color, fontWeight = FontWeight.Bold)
    }
}

/** A big tappable choice: emoji, title and a short line under it; outlined in the primary colour when chosen. */
@Composable
private fun ChoiceTile(emoji: String, color: Color, title: String, subtitle: String, selected: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = if (selected) MaterialTheme.colorScheme.primary.copy(alpha = 0.08f) else MaterialTheme.colorScheme.surface,
        border = BorderStroke(if (selected) 2.dp else 1.dp, if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(enabled = enabled, onClick = onClick),
    ) {
        Row(modifier = Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            EmojiBadge(emoji, color)
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(title, fontWeight = FontWeight.Bold)
                if (subtitle.isNotBlank()) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (selected) Text("✓", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        }
    }
}

/**
 * Adding a printer as three short steps (connection → pick the printer → what it prints) and a last screen that
 * offers a test page, instead of one long form. Picking the connection starts the search by itself.
 */
@Composable
private fun AddPrinterWizard(arabic: Boolean, onDismiss: () -> Unit, onTest: (ServerPrinter) -> Unit) {
    fun t(ar: String, en: String) = if (arabic) ar else en
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val service = PrintCenter.service ?: return
    val transports = service.transports
    var step by remember { mutableIntStateOf(1) }
    var kind by remember { mutableStateOf<String?>(null) }
    var name by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var role by remember { mutableStateOf(ROLE_RECEIPT) }
    var width by remember { mutableIntStateOf(80) }
    var feed by remember { mutableIntStateOf(3) }
    var found by remember { mutableStateOf<List<DiscoveredPrinter>>(emptyList()) }
    var searching by remember { mutableStateOf(false) }
    var searched by remember { mutableStateOf(false) }
    var manual by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf<ServerPrinter?>(null) }
    val transport = kind?.let { service.transport(it) }

    fun search() {
        val tr = transport ?: return
        searching = true
        error = null
        found = emptyList()
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { tr.discover() } }
            searching = false
            searched = true
            result.onSuccess { found = it }.onFailure { error = it.message }
            if (tr.kind == "usb") (tr as? UsbPrinterTransport)?.requestMissingPermissions()
        }
    }

    val btPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) search() else error = t("بدون إذن البلوتوث لا يمكن الوصول إلى الطابعة", "Bluetooth permission is needed to reach the printer")
    }

    fun searchWithPermission() {
        if (kind == "bluetooth" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            btPermission.launch(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            search()
        }
    }

    // Each time the connection changes, look for printers straight away.
    LaunchedEffect(kind) { if (kind != null) searchWithPermission() }

    val titles = listOf(
        t("كيف تتصل الطابعة؟", "How is the printer connected?"),
        t("اختر الطابعة", "Pick the printer"),
        t("ماذا ستطبع؟", "What will it print?"),
    )

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (saved == null) {
                    Text(t("الخطوة $step من 3", "Step $step of 3"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                    LinearProgressIndicator(progress = { step / 3f }, modifier = Modifier.fillMaxWidth())
                    Text(titles[step - 1])
                } else {
                    Text(t("تمت إضافة الطابعة 🎉", "Printer added 🎉"))
                }
            }
        },
        text = {
            Column(
                modifier = Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                val done = saved
                when {
                    done != null -> {
                        Text(
                            t(
                                "«${done.name}» جاهزة. اطبع صفحة تجربة للتأكد أن الورق يخرج بشكل صحيح.",
                                "“${done.name}” is ready. Print a test page to check the paper comes out right.",
                            ),
                        )
                    }
                    step == 1 -> transports.forEach { tr ->
                        val look = kindLook(tr.kind)
                        ChoiceTile(
                            emoji = look.emoji,
                            color = look.color,
                            title = if (arabic) tr.labelAr else tr.labelEn,
                            subtitle = if (arabic) look.hintAr else look.hintEn,
                            selected = kind == tr.kind,
                        ) {
                            if (kind != tr.kind) {
                                kind = tr.kind
                                address = ""
                                manual = false
                                searched = false
                                if (!tr.supportsPdf) role = ROLE_RECEIPT
                            }
                            step = 2
                        }
                    }
                    step == 2 -> {
                        if (searching) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                                Spacer(Modifier.width(10.dp))
                                Text(if (kind == "network") t("نبحث في الشبكة… قد يأخذ ذلك بضع ثوانٍ", "Searching the network… this can take a few seconds") else t("نبحث عن الطابعات…", "Looking for printers…"))
                            }
                        }
                        found.forEach { d ->
                            ChoiceTile(
                                emoji = "🖨️",
                                color = kindLook(kind ?: "").color,
                                title = d.name,
                                subtitle = listOf(d.address, d.detail).filter { it.isNotBlank() }.joinToString(" · "),
                                selected = address == d.address,
                            ) {
                                address = d.address
                                if (name.isBlank() || found.any { it.name == name }) name = d.name
                            }
                        }
                        if (searched && !searching && found.isEmpty()) {
                            Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f)) {
                                Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Text(t("لم نجد طابعة", "No printer found"), fontWeight = FontWeight.Bold)
                                    Text(
                                        when (kind) {
                                            "bluetooth" -> t("شغّل الطابعة واقرنها من إعدادات البلوتوث، ثم ارجع واضغط «بحث مرة أخرى».", "Turn the printer on and pair it in Bluetooth settings, then come back and search again.")
                                            "usb" -> t("تأكد أن الكابل موصول والطابعة تعمل، ووافق على طلب الإذن إن ظهر.", "Check the cable and power, and allow access if asked.")
                                            else -> t("تأكد أن الطابعة على نفس الشبكة، أو اكتب عنوانها يدوياً.", "Make sure it's on the same network, or type its address.")
                                        },
                                        style = MaterialTheme.typography.bodySmall,
                                    )
                                }
                            }
                        }
                        error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(onClick = { searchWithPermission() }, enabled = !searching) { Text(t("بحث مرة أخرى", "Search again")) }
                            if (kind == "bluetooth") {
                                TextButton(onClick = {
                                    runCatching { context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                                }) { Text(t("إعدادات البلوتوث", "Bluetooth settings")) }
                            }
                        }
                        if (!manual) {
                            TextButton(onClick = { manual = true }) { Text(t("إدخال العنوان يدوياً", "Type the address instead")) }
                        } else {
                            OutlinedTextField(
                                value = address,
                                onValueChange = { address = it.trim() },
                                label = { Text(if (kind == "network") t("عنوان IP للطابعة", "Printer IP address") else t("العنوان", "Address")) },
                                placeholder = { if (kind == "network") Text("192.168.1.50") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                    else -> {
                        OutlinedTextField(
                            value = name,
                            onValueChange = { name = it },
                            label = { Text(t("اسم يظهر للموظفين", "Name staff will see")) },
                            placeholder = { Text(t("مثال: طابعة الاستقبال", "e.g. Front desk")) },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        ChoiceTile("🧾", Color(0xFFEF6C00), t("إيصالات حرارية", "Thermal receipts"), t("فواتير، أرقام الدور، ملصقات", "Bills, queue tickets, labels"), selected = role == ROLE_RECEIPT) { role = ROLE_RECEIPT }
                        val pdfOk = transport?.supportsPdf == true
                        ChoiceTile(
                            "📄",
                            Color(0xFF3949AB),
                            t("مستندات A4/A5", "A4/A5 documents"),
                            if (pdfOk) t("وصفات وتقارير على ورق عادي", "Prescriptions and reports on plain paper") else t("غير متاح بهذا النوع من الاتصال", "Not available on this connection"),
                            selected = role == ROLE_DOCUMENT,
                            enabled = pdfOk,
                        ) { role = ROLE_DOCUMENT }
                        if (role == ROLE_RECEIPT) {
                            Text(t("عرض الورق", "Paper width"), fontWeight = FontWeight.Bold)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                                listOf(58, 80).forEach { w ->
                                    Box(Modifier.weight(1f)) {
                                        ChoiceTile("📏", Color(0xFF546E7A), "$w " + t("مم", "mm"), if (w == 58) t("صغيرة", "Small") else t("الأشيع", "Most common"), selected = width == w) { width = w }
                                    }
                                }
                            }
                            Text(t("مسافة بعد القص: $feed أسطر", "Feed before cut: $feed lines"), style = MaterialTheme.typography.bodySmall)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                listOf(2, 3, 5).forEach { n ->
                                    if (feed == n) Button(onClick = {}) { Text("$n") } else OutlinedButton(onClick = { feed = n }) { Text("$n") }
                                }
                            }
                        }
                        error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
                    }
                }
            }
        },
        confirmButton = {
            val done = saved
            when {
                done != null -> Button(onClick = { onTest(done); onDismiss() }) { Text(t("طباعة صفحة تجربة", "Print a test page")) }
                step == 1 -> Unit
                step == 2 -> Button(onClick = { step = 3; error = null }, enabled = address.isNotBlank()) { Text(t("التالي", "Next")) }
                else -> Button(onClick = {
                    runCatching {
                        service.savePrinter(
                            ServerPrinter(name = name.ifBlank { address }, kind = kind!!, address = address, role = role, paperWidth = width, feedLines = feed),
                        )
                    }.onSuccess { saved = it }.onFailure { error = it.message }
                }) { Text(t("حفظ", "Save")) }
            }
        },
        dismissButton = {
            when {
                saved != null -> TextButton(onClick = onDismiss) { Text(t("لاحقاً", "Later")) }
                step > 1 -> TextButton(onClick = { step--; error = null }) { Text(t("رجوع", "Back")) }
                else -> TextButton(onClick = onDismiss) { Text(t("إلغاء", "Cancel")) }
            }
        },
    )
}
