package com.clinichost.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import com.clinichost.app.service.UsbPrinterTransport
import com.clinicsystem.api.printing.PrintCenter
import com.clinicsystem.api.printing.ROLE_DOCUMENT
import com.clinicsystem.api.printing.ROLE_RECEIPT
import com.clinicsystem.api.printing.ServerPrinter
import com.clinicsystem.core.printing.DiscoveredPrinter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The printers this server prints on for the browser version of the app (and any device that
 * chooses "print through the server"). Shown in both the simple and the advanced dashboard.
 */
@Composable
internal fun PrintersSection(arabic: Boolean) {
    fun t(ar: String, en: String) = if (arabic) ar else en
    val scope = rememberCoroutineScope()
    val service = PrintCenter.service
    var version by remember { mutableIntStateOf(0) }
    var adding by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }

    DisposableEffect(service) {
        val listener: () -> Unit = { version++ }
        service?.addListener(listener)
        onDispose { service?.removeListener(listener) }
    }

    if (service == null) {
        Text(t("شغّل الخادم أولاً لإعداد الطابعات.", "Start the server to set up printers."), style = MaterialTheme.typography.bodySmall)
        return
    }
    val settings = remember(version) { service.settings() }
    val jobs = remember(version) { service.recentJobs() }

    Text(
        t(
            "الطابعات الموصولة بهذا الجهاز (بلوتوث أو USB) أو الموجودة على الشبكة. نسخة الويب ترسل الطبعات إلى هنا فيطبعها الخادم.",
            "Printers attached to this device (Bluetooth or USB) or on the network. The web version sends its prints here and the server prints them.",
        ),
        style = MaterialTheme.typography.bodySmall,
    )

    if (settings.printers.isEmpty()) {
        Text(t("لا توجد طابعات بعد.", "No printers yet."), fontWeight = FontWeight.Bold)
    }
    settings.printers.forEach { p ->
        val isDefault = p.id == settings.defaultReceiptId || p.id == settings.defaultDocumentId
        Column(modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            Text(
                (if (isDefault) "★ " else "") + p.name,
                fontWeight = FontWeight.Bold,
            )
            val roleText = if (p.role == ROLE_DOCUMENT) t("مستندات A4/A5", "A4/A5 documents") else t("إيصالات ${p.paperWidth} مم", "${p.paperWidth} mm receipts")
            val kindText = service.transport(p.kind)?.let { if (arabic) it.labelAr else it.labelEn } ?: p.kind
            Text("$roleText · $kindText · ${p.address}", style = MaterialTheme.typography.bodySmall)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = {
                    message = t("جارٍ إرسال صفحة تجربة…", "Sending a test page…")
                    scope.launch {
                        message = withContext(Dispatchers.IO) {
                            runCatching { service.testPrint(p.id, "host") }
                                .fold({ t("تم إرسال صفحة التجربة إلى ${p.name}", "Test page sent to ${p.name}") }, { it.message })
                        }
                    }
                }) { Text(t("طباعة تجربة", "Test print")) }
                if (!isDefault) {
                    TextButton(onClick = { service.setDefault(p.role, p.id) }) { Text(t("اجعلها الافتراضية", "Make default")) }
                }
                TextButton(onClick = { service.deletePrinter(p.id) }) { Text(t("حذف", "Remove"), color = MaterialTheme.colorScheme.error) }
            }
            HorizontalDivider()
        }
    }

    message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary) }

    Button(onClick = { adding = true }, modifier = Modifier.fillMaxWidth()) { Text(t("إضافة طابعة", "Add printer")) }

    if (jobs.isNotEmpty()) {
        Text(t("آخر الطبعات", "Recent prints"), fontWeight = FontWeight.Bold)
        jobs.take(5).forEach { j ->
            Text(
                (if (j.ok) "✓ " else "✗ ") + "${j.at.takeLast(8)} · ${j.title} · ${j.printerName}" + (j.message?.let { " — $it" } ?: ""),
                style = MaterialTheme.typography.bodySmall,
                color = if (j.ok) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.error,
            )
        }
    }

    if (adding) {
        AddPrinterDialog(arabic = arabic, onDismiss = { adding = false }, onSaved = {
            adding = false
            message = t("تم حفظ الطابعة", "Printer saved")
        })
    }
}

@Composable
private fun AddPrinterDialog(arabic: Boolean, onDismiss: () -> Unit, onSaved: () -> Unit) {
    fun t(ar: String, en: String) = if (arabic) ar else en
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val service = PrintCenter.service ?: return
    val transports = service.transports
    var kind by remember { mutableStateOf(transports.firstOrNull { it.kind == "bluetooth" }?.kind ?: transports.first().kind) }
    var name by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var role by remember { mutableStateOf(ROLE_RECEIPT) }
    var width by remember { mutableIntStateOf(80) }
    var found by remember { mutableStateOf<List<DiscoveredPrinter>>(emptyList()) }
    var searching by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val transport = service.transport(kind)

    fun search() {
        searching = true
        error = null
        found = emptyList()
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { transport?.discover().orEmpty() } }
            searching = false
            result.onSuccess {
                found = it
                if (it.isEmpty()) error = t("لم يتم العثور على شيء. للبلوتوث: اقرن الطابعة أولاً من إعدادات البلوتوث في الجهاز.", "Nothing found. For Bluetooth, pair the printer in the device's Bluetooth settings first.")
            }.onFailure { error = it.message }
            if (kind == "usb") (transport as? UsbPrinterTransport)?.requestMissingPermissions()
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

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(t("إضافة طابعة", "Add printer")) },
        text = {
            Column(
                modifier = Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(t("طريقة الاتصال", "Connection"), fontWeight = FontWeight.Bold)
                transports.forEach { tr ->
                    FilterChip(
                        selected = kind == tr.kind,
                        onClick = {
                            kind = tr.kind
                            found = emptyList()
                            error = null
                            if (!tr.supportsPdf) role = ROLE_RECEIPT
                        },
                        label = { Text(if (arabic) tr.labelAr else tr.labelEn) },
                    )
                }
                OutlinedButton(onClick = { searchWithPermission() }, enabled = !searching, modifier = Modifier.fillMaxWidth()) {
                    if (searching) CircularProgressIndicator(modifier = Modifier.padding(end = 8.dp).size(18.dp), strokeWidth = 2.dp)
                    Text(if (kind == "network") t("بحث في الشبكة", "Search the network") else t("بحث عن الطابعات", "Find printers"))
                }
                found.forEach { d ->
                    ElevatedCard(modifier = Modifier.fillMaxWidth().clickable {
                        address = d.address
                        if (name.isBlank() || found.any { it.name == name }) name = d.name
                    }) {
                        Column(modifier = Modifier.padding(10.dp)) {
                            Text((if (address == d.address) "● " else "") + d.name, fontWeight = FontWeight.Bold)
                            Text(listOf(d.address, d.detail).filter { it.isNotBlank() }.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                OutlinedTextField(
                    value = address,
                    onValueChange = { address = it.trim() },
                    label = { Text(if (kind == "network") t("عنوان IP للطابعة", "Printer IP address") else t("العنوان", "Address")) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text(t("اسم الطابعة", "Printer name")) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Text(t("نوع الطباعة", "What it prints"), fontWeight = FontWeight.Bold)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    FilterChip(selected = role == ROLE_RECEIPT, onClick = { role = ROLE_RECEIPT }, label = { Text(t("إيصالات حرارية", "Receipts")) })
                    if (transport?.supportsPdf == true) {
                        FilterChip(selected = role == ROLE_DOCUMENT, onClick = { role = ROLE_DOCUMENT }, label = { Text(t("مستندات A4/A5", "A4/A5 documents")) })
                    }
                }
                if (role == ROLE_RECEIPT) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(selected = width == 58, onClick = { width = 58 }, label = { Text("58 mm") })
                        FilterChip(selected = width == 80, onClick = { width = 80 }, label = { Text("80 mm") })
                    }
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
            }
        },
        confirmButton = {
            Button(onClick = {
                runCatching {
                    service.savePrinter(ServerPrinter(name = name.ifBlank { address }, kind = kind, address = address, role = role, paperWidth = width))
                }.onSuccess { onSaved() }.onFailure { error = it.message }
            }, enabled = address.isNotBlank()) { Text(t("حفظ", "Save")) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(t("إلغاء", "Cancel")) } },
    )
}
