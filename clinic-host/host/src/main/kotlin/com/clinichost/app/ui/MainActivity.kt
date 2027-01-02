package com.clinichost.app.ui

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Send
import androidx.compose.material.icons.filled.Settings as SettingsIcon
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.AdminAccountClient
import com.clinichost.app.service.BackupManager
import com.clinichost.app.service.BackupWorker
import com.clinichost.app.service.ClinicHostForegroundService
import com.clinichost.app.service.DeviceStatus
import com.clinichost.app.service.DeviceStatus.freeGbText
import com.clinichost.app.service.DeviceStatus.totalGbText
import com.clinichost.app.service.DeviceStatus.usedGbText
import com.clinichost.app.service.HotspotManager
import com.clinichost.app.service.HotspotState
import com.clinichost.app.service.PublicTunnelHost
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.TunnelStatus
import com.clinichost.app.service.ServerStatus
import com.clinichost.app.service.SmsResult
import com.clinichost.app.service.SmsReminderSender
import com.clinichost.app.service.TailscaleStatus
import com.clinicsystem.core.monitoring.ConnectedClientsTracker
import java.text.DateFormat
import java.time.Duration
import java.time.Instant
import java.util.Date
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {

    private lateinit var settings: ServerSettingsStore
    private var pendingSms: Pair<String, String>? = null
    private var smsResult by mutableStateOf<SmsResult?>(null)

    /** Opened by the clinic app's "move the server" button (see ServerMove). */
    private var autoMove by mutableStateOf(false)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(com.clinichost.app.service.ServerMove.EXTRA_MOVE, false)) autoMove = true
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = ServerSettingsStore(applicationContext)
        // First open after an install or update: the web app's home-screen icon (asks once).
        com.clinichost.app.service.WebAppShortcut.onAppStart(this)
        autoMove = savedInstanceState == null && intent.getBooleanExtra(com.clinichost.app.service.ServerMove.EXTRA_MOVE, false)

        val notificationPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }

        val hotspotPermissions = buildList {
            add(Manifest.permission.ACCESS_FINE_LOCATION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) add(Manifest.permission.NEARBY_WIFI_DEVICES)
        }.toTypedArray()
        val locationPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { results ->
            if (results.values.all { it }) HotspotManager.start(this, settings.hotspotSsid, settings.hotspotPassword)
        }

        val smsPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val (phone, message) = pendingSms ?: return@registerForActivityResult
            pendingSms = null
            smsResult = if (granted) {
                SmsReminderSender.send(this, phone, message)
            } else {
                SmsResult.Failed("SEND_SMS permission was denied")
            }
        }

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    ClinicHostScreen(
                        settings = settings,
                        autoMove = autoMove,
                        onRequestBatteryExemption = ::requestBatteryOptimizationExemption,
                        onStartHotspot = {
                            if (hotspotPermissions.all {
                                    androidx.core.content.ContextCompat.checkSelfPermission(this, it) ==
                                        android.content.pm.PackageManager.PERMISSION_GRANTED
                                }
                            ) {
                                HotspotManager.start(this, settings.hotspotSsid, settings.hotspotPassword)
                            } else {
                                locationPermissionLauncher.launch(hotspotPermissions)
                            }
                        },
                        onStopHotspot = HotspotManager::stop,
                        smsResult = smsResult,
                        onSendTestSms = { phone, message ->
                            smsResult = null
                            if (androidx.core.content.ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) ==
                                android.content.pm.PackageManager.PERMISSION_GRANTED
                            ) {
                                smsResult = SmsReminderSender.send(this, phone, message)
                            } else {
                                pendingSms = phone to message
                                smsPermissionLauncher.launch(Manifest.permission.SEND_SMS)
                            }
                        },
                    )
                }
            }
        }
    }

    private fun requestBatteryOptimizationExemption() {
        val powerManager = getSystemService(PowerManager::class.java)
        if (powerManager.isIgnoringBatteryOptimizations(packageName)) return
        startActivity(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")),
        )
    }
}

/** True once the user has exempted this app from Doze/App Standby battery optimization. */
private fun isIgnoringBatteryOptimizations(context: android.content.Context): Boolean {
    val powerManager = context.getSystemService(PowerManager::class.java) ?: return false
    return powerManager.isIgnoringBatteryOptimizations(context.packageName)
}

/**
 * True if Android (or an OEM battery manager surfaced through the standard Settings screen) has
 * restricted this app's background activity — a separate switch from the Doze exemption above,
 * found under Settings → Apps → this app → Battery → Restricted.
 */
private fun isBackgroundRestricted(context: android.content.Context): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
    val activityManager = context.getSystemService(android.app.ActivityManager::class.java) ?: return false
    return activityManager.isBackgroundRestricted
}

private fun openAppSettings(context: android.content.Context) {
    context.startActivity(
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}")),
    )
}

@Composable
private fun ClinicHostScreen(
    settings: ServerSettingsStore,
    autoMove: Boolean,
    onRequestBatteryExemption: () -> Unit,
    onStartHotspot: () -> Unit,
    onStopHotspot: () -> Unit,
    smsResult: SmsResult?,
    onSendTestSms: (phone: String, message: String) -> Unit,
) {
    val status by ClinicHostForegroundService.statusFlow.collectAsState()
    val hotspotStatus by HotspotManager.statusFlow.collectAsState()
    val context = androidx.compose.ui.platform.LocalContext.current
    val smsAvailable = remember { SmsReminderSender.isAvailable(context) }
    var simpleMode by remember { mutableStateOf(settings.simpleMode) }

    LaunchedEffect(hotspotStatus) {
        if (hotspotStatus is HotspotState.On) ClinicHostForegroundService.refreshLanAddresses()
    }

    // The clinic app's copy of the server, after it moved to the standalone app: nothing to run here.
    if (com.clinichost.app.service.ServerMove.movedAway(context)) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) { MovedAwayScreen() }
        return
    }

    Column(modifier = Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Box(modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) { ServerMoveSection(autoMove = autoMove) }
            Box(modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) { WebAppSection() }
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.End,
        ) {
            AssistChip(
                onClick = {
                    simpleMode = !simpleMode
                    settings.simpleMode = simpleMode
                },
                label = { Text(if (simpleMode) "الوضع: بسيط ↔ متقدم" else "Mode: advanced ↔ simple") },
            )
        }
        if (simpleMode) {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                SimpleDashboard(
                    status = status,
                    hotspotStatus = hotspotStatus,
                    settings = settings,
                    onStartHotspot = onStartHotspot,
                    onStopHotspot = onStopHotspot,
                    onRequestBatteryExemption = onRequestBatteryExemption,
                )
            }
        } else {
            AdvancedDashboard(
                status = status,
                hotspotStatus = hotspotStatus,
                settings = settings,
                smsAvailable = smsAvailable,
                smsResult = smsResult,
                onSendTestSms = onSendTestSms,
                onStartHotspot = onStartHotspot,
                onStopHotspot = onStopHotspot,
                onRequestBatteryExemption = onRequestBatteryExemption,
            )
        }
    }
}

@Composable
private fun AdvancedDashboard(
    status: ServerStatus,
    hotspotStatus: HotspotState,
    settings: ServerSettingsStore,
    smsAvailable: Boolean,
    smsResult: SmsResult?,
    onSendTestSms: (phone: String, message: String) -> Unit,
    onStartHotspot: () -> Unit,
    onStopHotspot: () -> Unit,
    onRequestBatteryExemption: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var port by remember { mutableStateOf(settings.port.toString()) }
    var autoStart by remember { mutableStateOf(settings.autoStartOnBoot) }

    var page by rememberSaveable { mutableStateOf<String?>(null) }
    BackHandler(enabled = page != null) { page = null }
    val https by LocalHttps.status.collectAsState()
    val statusSubtitle = when (status) {
        is ServerStatus.Running -> status.lanAddresses.firstOrNull()?.let { "Running · http://$it:${status.port}" } ?: "Running"
        is ServerStatus.Starting -> "Starting…"
        is ServerStatus.Stopped -> "Stopped"
        is ServerStatus.Failed -> "Failed to start"
    }
    val hotspotSubtitle = when (hotspotStatus) {
        is HotspotState.On -> "On · ${hotspotStatus.ssid}"
        is HotspotState.Starting -> "Starting…"
        is HotspotState.Failed -> "Could not start"
        else -> "Off"
    }
    val httpsSubtitle = when (val st = https) {
        is LocalHttpsStatus.Ready -> st.name
        is LocalHttpsStatus.Working -> "Preparing…"
        is LocalHttpsStatus.Problem -> "Problem"
        LocalHttpsStatus.Off -> "Off"
    }

    val current = page
    if (current != null) {
        val title = when (current) {
        "status" -> "Status and addresses"
        "hotspot" -> "Local hotspot"
        "tailscale" -> "Remote access (Tailscale)"
        "tunnel" -> "Internet access (secure tunnel)"
        "https" -> "Fixed name (DNS) and HTTPS"
        "sms" -> "SMS reminders"
        "backup" -> "Backup & restore"
        "settings" -> "Server settings"
        "ai" -> "AI Assistant"
        "admin" -> "Admin account"
        "power" -> "Power settings"
        "printers" -> "Printers"
        "updates" -> "Server updates"
        "remote" -> "التحكم عن بُعد وكلمة السر"
        "ntfy" -> "إشعارات الهواتف (ntfy)"
        else -> ""
        }
        SettingsPage(title = title, onBack = { page = null }) {
            when (current) {
            "updates" -> ServerUpdateSection()
            "remote" -> RemoteControlSection(settings = settings, status = status)
            "ntfy" -> NtfySection(settings = settings)
            "status" -> {
                DeviceStatusCard()
                StatusCard(status)
                ServerLinksCard(status = status, settings = settings, arabic = false)
            }
            "hotspot" -> {
            Text(
                "No Wi-Fi network to join? Start a local-only hotspot so other devices can still " +
                    "reach this server directly — it doesn't share this device's internet, only lets " +
                    "devices talk to each other on this one.",
                style = MaterialTheme.typography.bodySmall,
            )
            HotspotCredentialsSection(settings = settings, enabled = hotspotStatus is HotspotState.Off || hotspotStatus is HotspotState.Failed)
            HotspotSection(hotspotStatus = hotspotStatus, onStart = onStartHotspot, onStop = onStopHotspot)
            }
            "tailscale" -> {
            Text(
                "Lets a device outside this Wi-Fi network (a doctor's phone, another location) " +
                    "reach this server securely over the internet, using the exact address this " +
                    "device gets assigned below.",
                style = MaterialTheme.typography.bodySmall,
            )
            RemoteAccessSection(settings = settings)
            }
            "tunnel" -> {
            Text(
                "Lets devices anywhere reach this server over HTTPS, with no Tailscale and nothing to open on the " +
                    "router: this tablet opens one outgoing connection to the cloud server. Without internet " +
                    "the local network keeps working as usual.",
                style = MaterialTheme.typography.bodySmall,
            )
            PublicAccessSection(settings = settings)
            }
            "https" -> {
            Text(
                "Opens the system at https://azo-clinic.local:8443 with no internet at all, also over this tablet's " +
                    "own hotspot. The server makes its own certificate and follows a new IP by itself; each device " +
                    "trusts it once from http://<this tablet>:8080/https-setup. Optionally, a DuckDNS name gives a " +
                    "public certificate instead (needs internet now and then).",
                style = MaterialTheme.typography.bodySmall,
            )
            LocalHttpsSection(settings = settings)
            }
            "sms" -> {
            if (smsAvailable) {
                Text(
                    "This device has cellular hardware. Send a test message to confirm it can " +
                        "actually reach a SIM before wiring this into real reminders.",
                    style = MaterialTheme.typography.bodySmall,
                )
                SmsTestSection(result = smsResult, onSend = onSendTestSms)
            } else {
                Text(
                    "This device has no cellular radio (Wi-Fi-only hardware), so it can't send SMS " +
                        "itself. This needs a SIM-capable device to work at all.",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            }
            "backup" -> {
            Text(
                if (status is ServerStatus.Stopped) {
                    "Saves the database and any uploaded patient files into one file you can copy " +
                        "off this device. Losing this tablet without a backup means losing all clinic data."
                } else {
                    "Stop the server first — backing up or restoring while it's running could copy a " +
                        "half-written file."
                },
                style = MaterialTheme.typography.bodySmall,
            )
            BackupSection(enabled = status is ServerStatus.Stopped)

            var autoBackup by remember { mutableStateOf(settings.autoBackupEnabled) }
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.weight(1f)) {
                    Text("Automatic daily backup")
                    Text(
                        "Briefly stops the server once a day to back up safely, then restarts it. " +
                            "Keeps the 7 most recent automatic backups.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
                Switch(
                    checked = autoBackup,
                    onCheckedChange = { checked ->
                        autoBackup = checked
                        settings.autoBackupEnabled = checked
                        if (checked) BackupWorker.schedule(context) else BackupWorker.cancel(context)
                    },
                )
            }
            }
            "settings" -> {
            Text(
                "Changes take effect the next time the server starts.",
                style = MaterialTheme.typography.bodySmall,
            )

            OutlinedTextField(
                value = port,
                onValueChange = { port = it.filter(Char::isDigit).take(5) },
                label = { Text("Port") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )

            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("Start automatically on boot", modifier = Modifier.weight(1f))
                Switch(checked = autoStart, onCheckedChange = { autoStart = it; settings.autoStartOnBoot = it })
            }

            Button(
                onClick = { port.toIntOrNull()?.let { settings.port = it } },
                modifier = Modifier.fillMaxWidth(),
            ) { Text("Save settings") }
            }
            "ai" -> {
            Text(
                "Lets staff extract dental-chart notes from free text and ask the in-app assistant " +
                    "questions, using Anthropic's Claude. Off by default and needs your own Anthropic " +
                    "API key (console.anthropic.com) — never shared with anyone else. Changes take " +
                    "effect the next time the server starts.",
                style = MaterialTheme.typography.bodySmall,
            )
            AiAssistantSection(settings = settings)
            }
            "admin" -> {
            Text(
                "The password below was generated once for this install — never clinic-system's " +
                    "insecure development default. Renaming or changing it here updates the real " +
                    "account other devices log in with, not just what's shown on this screen.",
                style = MaterialTheme.typography.bodySmall,
            )
            AdminAccountSection(settings = settings, serverPort = (status as? ServerStatus.Running)?.port)
            }
            "printers" -> {
                PrintersSection(arabic = false)
            }
            "power" -> {
            Text(
                "Checked live from Android — these can be silently reset by a system update, so it's " +
                    "worth confirming again after one.",
                style = MaterialTheme.typography.bodySmall,
            )
            PowerSettingsSection(onRequestBatteryExemption = onRequestBatteryExemption)
            }
            }
        }
        return
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.surfaceContainerLow)
            .verticalScroll(rememberScrollState())
            .padding(vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        ServerProfileHeader(status = status, subtitle = statusSubtitle)
            SettingsGroup {
                SettingsRow(Icons.Filled.Info, Color(0xFF2AABEE), "Status and addresses", statusSubtitle, showDivider = true) { page = "status" }
                SettingsRow(Icons.Filled.Share, Color(0xFFF5A623), "Local hotspot", hotspotSubtitle, showDivider = true) { page = "hotspot" }
                SettingsRow(Icons.Filled.Lock, Color(0xFF34C759), "Fixed name (DNS) and HTTPS", httpsSubtitle, showDivider = true) { page = "https" }
                SettingsRow(Icons.Filled.Place, Color(0xFFAF52DE), "Remote access (Tailscale)", "Reach the server from outside the clinic", showDivider = true) { page = "tailscale" }
                SettingsRow(Icons.Filled.Send, Color(0xFF32ADE6), "Internet access (secure tunnel)", "Through the cloud server, nothing to open on the router", showDivider = false) { page = "tunnel" }
            }
            SettingsGroup {
                SettingsRow(Icons.Filled.Refresh, Color(0xFF00A99D), "Backup & restore", "Copy the clinic data off this device", showDivider = true) { page = "backup" }
                SettingsRow(Icons.Filled.Email, Color(0xFFFF2D55), "SMS reminders", if (smsAvailable) "Test sending from this device" else "This device has no SIM", showDivider = true) { page = "sms" }
                SettingsRow(Icons.Filled.Star, Color(0xFF5856D6), "AI Assistant", if (settings.aiEnabled) "On" else "Off", showDivider = true) { page = "ai" }
                SettingsRow(Icons.Filled.List, Color(0xFF007AFF), "Printers", "Print from the web version on this device's printers", showDivider = false) { page = "printers" }
            }
            SettingsGroup {
                SettingsRow(Icons.Filled.SettingsIcon, Color(0xFF8E8E93), "Server settings", "Port and start on boot", showDivider = true) { page = "settings" }
                SettingsRow(Icons.Filled.Person, Color(0xFFFF3B30), "Admin account", settings.adminEmail, showDivider = true) { page = "admin" }
                SettingsRow(Icons.Filled.Lock, Color(0xFF5856D6), "التحكم عن بُعد وكلمة السر", "Web settings page, server password, SMS start/stop", showDivider = true) { page = "remote" }
                SettingsRow(Icons.Filled.Notifications, Color(0xFF338574), "إشعارات الهواتف (ntfy)", if (settings.ntfy.enabled) "On" else "Off", showDivider = true) { page = "ntfy" }
                SettingsRow(Icons.Filled.Warning, Color(0xFFFF9500), "Power settings", "Keep the server running with the screen off", showDivider = com.clinichost.app.update.ServerUpdater.isStandalone(context)) { page = "power" }
                if (com.clinichost.app.update.ServerUpdater.isStandalone(context)) {
                    SettingsRow(Icons.Filled.Refresh, Color(0xFF34C759), "Server updates", "Version ${com.clinichost.app.update.ServerUpdater.currentVersionName(context)}", showDivider = false) { page = "updates" }
                }
            }
        Spacer(modifier = Modifier.height(24.dp))
    }
}

/**
 * Renames the admin account or changes its password by calling the running server's own HTTP
 * API (see [AdminAccountClient]) — editing [ServerSettingsStore]'s cached copy alone wouldn't
 * touch the real account once it's been bootstrapped once. Disabled while the server is stopped,
 * since there's nothing listening on [serverPort] to call.
 */
@Composable
private fun AdminAccountSection(settings: ServerSettingsStore, serverPort: Int?) {
    val scope = rememberCoroutineScope()
    var username by remember { mutableStateOf(settings.adminUsername) }
    var email by remember { mutableStateOf(settings.adminEmail) }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }
    var isBusy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageIsError by remember { mutableStateOf(false) }

    val enabled = serverPort != null && !isBusy

    fun report(outcome: AdminAccountClient.Outcome, successText: String) {
        isBusy = false
        when (outcome) {
            is AdminAccountClient.Outcome.Success -> {
                message = successText
                messageIsError = false
            }
            is AdminAccountClient.Outcome.Failure -> {
                message = outcome.message
                messageIsError = true
            }
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (serverPort == null) {
            Text("Start the server first to rename the account or change its password.", style = MaterialTheme.typography.bodySmall)
        }

        OutlinedTextField(
            value = username,
            onValueChange = { username = it },
            label = { Text("Admin username") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = email,
            onValueChange = { email = it },
            label = { Text("Admin login email") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        Button(
            enabled = enabled && username.isNotBlank() && email.isNotBlank(),
            onClick = {
                val port = serverPort ?: return@Button
                isBusy = true
                message = null
                scope.launch {
                    val outcome = withContext(Dispatchers.IO) {
                        AdminAccountClient.rename(port, settings.adminEmail, settings.adminPassword, username, email)
                    }
                    if (outcome is AdminAccountClient.Outcome.Success) {
                        settings.adminUsername = username
                        settings.adminEmail = email
                    }
                    report(outcome, "Renamed. Use the new email to log in from now on.")
                }
            },
        ) { Text("Rename account") }

        if (showPassword) {
            CopyableValue(settings.adminPassword, label = "Current password")
        }
        TextButton(onClick = { showPassword = !showPassword }) {
            Text(if (showPassword) "Hide current password" else "Show current password")
        }

        OutlinedTextField(
            value = newPassword,
            onValueChange = { newPassword = it },
            label = { Text("New password (min. 8 characters)") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = confirmPassword,
            onValueChange = { confirmPassword = it },
            label = { Text("Confirm new password") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        Button(
            enabled = enabled && newPassword.length >= 8 && newPassword == confirmPassword,
            onClick = {
                val port = serverPort ?: return@Button
                isBusy = true
                message = null
                val passwordToSet = newPassword
                scope.launch {
                    val outcome = withContext(Dispatchers.IO) {
                        AdminAccountClient.changePassword(port, settings.adminEmail, settings.adminPassword, passwordToSet)
                    }
                    if (outcome is AdminAccountClient.Outcome.Success) {
                        settings.setAdminPassword(passwordToSet)
                        newPassword = ""
                        confirmPassword = ""
                    }
                    report(outcome, "Password changed.")
                }
            },
        ) { Text("Change password") }

        message?.let {
            Text(it, color = if (messageIsError) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary)
        }
    }
}

/**
 * Server-side opt-in for [com.clinicsystem.ai.AiService]: a switch plus the Anthropic API key
 * that switch alone can't do anything without. Stored in [ServerSettingsStore]'s encrypted
 * prefs, same as [ServerSettingsStore.adminPassword], and only takes effect on the next server
 * start since [ClinicHostForegroundService] resolves [com.clinicsystem.core.config.AppConfig]
 * once at `onStartCommand`.
 */
@Composable
private fun LocalHttpsSection(settings: ServerSettingsStore) {
    var offline by remember { mutableStateOf(settings.localHttpsEnabled) }
    var hostName by remember { mutableStateOf(settings.localHostName) }
    var domain by remember { mutableStateOf(settings.duckDnsDomain ?: "") }
    var token by remember { mutableStateOf(settings.duckDnsToken ?: "") }
    var port by remember { mutableStateOf(settings.httpsPort.toString()) }
    var showToken by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }
    val status by LocalHttps.status.collectAsState()
    val serverStatus by ClinicHostForegroundService.statusFlow.collectAsState()
    val plainPort = settings.port

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.weight(1f)) {
                Text("HTTPS without internet")
                Text("Own certificate + name.local, works on this tablet's hotspot", style = MaterialTheme.typography.bodySmall)
            }
            Switch(checked = offline, onCheckedChange = { offline = it; saved = false })
        }
        OutlinedTextField(
            value = hostName,
            onValueChange = { v -> hostName = v.lowercase().filter { it.isLetterOrDigit() || it == '-' }.take(63); saved = false },
            label = { Text("Name on the network (name.local)") },
            singleLine = true,
            enabled = offline,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = port,
            onValueChange = { port = it.filter(Char::isDigit).take(5); saved = false },
            label = { Text("HTTPS port") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        Text("Optional: DuckDNS (public certificate, needs internet sometimes)", style = MaterialTheme.typography.labelLarge)
        OutlinedTextField(
            value = domain,
            onValueChange = { domain = it; saved = false },
            label = { Text("DuckDNS name (e.g. azoclinic-local)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = token,
            onValueChange = { token = it; saved = false },
            label = { Text("DuckDNS token") },
            singleLine = true,
            visualTransformation = if (showToken) VisualTransformation.None else PasswordVisualTransformation(),
            modifier = Modifier.fillMaxWidth(),
        )
        TextButton(onClick = { showToken = !showToken }) { Text(if (showToken) "Hide token" else "Show token") }
        Button(
            onClick = {
                settings.localHttpsEnabled = offline
                hostName.trim('-').takeIf { it.isNotEmpty() }?.let { settings.localHostName = it }
                settings.duckDnsDomain = domain
                settings.duckDnsToken = token
                port.toIntOrNull()?.takeIf { it in 1024..65535 }?.let { settings.httpsPort = it }
                saved = true
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("Save") }
        if (saved) {
            Text(
                "Saved. Restart the server (Stop then Start above) to apply.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.primary,
            )
        }
        when (val st = status) {
            LocalHttpsStatus.Off -> Text("Off.", style = MaterialTheme.typography.bodySmall)
            is LocalHttpsStatus.Working -> Text(st.step + "…", style = MaterialTheme.typography.bodySmall)
            is LocalHttpsStatus.Ready -> {
                Text("Ready", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                CopyableValue(st.name, label = "Fixed name (DNS)")
                CopyableValue(st.url, label = "By name")
                st.addressUrl?.let { CopyableValue(it, label = "By number") }
                if (st.needsCaInstall) {
                    val lan = (serverStatus as? ServerStatus.Running)?.lanAddresses.orEmpty()
                    val setupHosts = (listOfNotNull(st.address) + lan).distinct()
                    Text("First time on a device, open this and install the clinic certificate (once per device):", style = MaterialTheme.typography.bodySmall)
                    setupHosts.forEach { CopyableValue("http://$it:$plainPort/https-setup") }
                }
                Text(
                    "Current address ${st.address ?: "?"} · certificate valid until ${st.expires.toString().substringBefore('T')}" +
                        if (st.needsCaInstall) " (renewed automatically)" else "",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            is LocalHttpsStatus.Problem -> Text(
                "Problem: ${st.message}" + (st.retryAt?.let { " · retrying at ${it.toString().substringAfter('T').take(5)} UTC" } ?: ""),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
            )
        }
    }
}

@Composable
private fun AiAssistantSection(settings: ServerSettingsStore) {
    var enabled by remember { mutableStateOf(settings.aiEnabled) }
    var mockMode by remember { mutableStateOf(settings.aiMockMode) }
    var apiKey by remember { mutableStateOf(settings.anthropicApiKey ?: "") }
    var showKey by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Enable AI features", modifier = Modifier.weight(1f))
            Switch(checked = enabled, onCheckedChange = { enabled = it; saved = false })
        }
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.weight(1f)) {
                Text("Demo mode (no API key needed)")
                Text(
                    "Answers every AI request with clearly-labeled fake data, so you can try the " +
                        "feature before you have a real key. Turn this off once you add one below.",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            Switch(checked = mockMode, onCheckedChange = { mockMode = it; saved = false })
        }
        OutlinedTextField(
            value = apiKey,
            onValueChange = { apiKey = it; saved = false },
            label = { Text("Anthropic API key") },
            singleLine = true,
            visualTransformation = if (showKey) VisualTransformation.None else PasswordVisualTransformation(),
            modifier = Modifier.fillMaxWidth(),
        )
        TextButton(onClick = { showKey = !showKey }) {
            Text(if (showKey) "Hide key" else "Show key")
        }
        Button(
            onClick = {
                settings.aiEnabled = enabled
                settings.aiMockMode = mockMode
                settings.anthropicApiKey = apiKey
                saved = true
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("Save AI settings") }
        if (enabled && !mockMode && apiKey.isBlank()) {
            Text(
                "Enabled but no API key is set and demo mode is off — AI features will stay " +
                    "unavailable until one is entered or demo mode is turned on.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
            )
        } else if (saved) {
            Text(
                "Saved. Restart the server (Stop then Start above) to apply.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.primary,
            )
        }
    }
}

@Composable
private fun PowerSettingsSection(onRequestBatteryExemption: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var batteryUnrestricted by remember { mutableStateOf(isIgnoringBatteryOptimizations(context)) }
    var backgroundRestricted by remember { mutableStateOf(isBackgroundRestricted(context)) }

    LaunchedEffect(Unit) {
        while (true) {
            batteryUnrestricted = isIgnoringBatteryOptimizations(context)
            backgroundRestricted = isBackgroundRestricted(context)
            kotlinx.coroutines.delay(3_000)
        }
    }

    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.weight(1f)) {
            Text("Battery optimization", fontWeight = FontWeight.Bold)
            Text(
                if (batteryUnrestricted) {
                    "✓ Disabled for this app — the server can keep running with the screen off"
                } else {
                    "⚠ Still enabled — Android may pause the server after the screen has been off " +
                        "for a while, disconnecting every device on the network"
                },
                style = MaterialTheme.typography.bodySmall,
                color = if (batteryUnrestricted) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error,
            )
        }
        if (!batteryUnrestricted) {
            Button(onClick = onRequestBatteryExemption) { Text("Fix") }
        }
    }

    if (backgroundRestricted) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
            Column(modifier = Modifier.weight(1f)) {
                Text("Background activity", fontWeight = FontWeight.Bold)
                Text(
                    "⚠ Restricted by Android — open this app's Settings → Battery and set it to " +
                        "\"Unrestricted\" or the server may stop while the app isn't on screen",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            OutlinedButton(onClick = { openAppSettings(context) }) { Text("Open settings") }
        }
    }
}

/**
 * The doctor-facing dashboard: what's actually running, whether it's backed up, and how to
 * connect a new device — no ports, no JDBC, no hotspot jargon. Every number here is real data
 * (server status, device storage/battery, backup history, recent request IPs), not a mockup
 * placeholder; there's deliberately no "connected devices by type" chart since the server has no
 * way to know if a client is a phone or a tablet, only that some IP made a request recently.
 */
@Composable
private fun SimpleDashboard(
    status: ServerStatus,
    hotspotStatus: HotspotState,
    settings: ServerSettingsStore,
    onStartHotspot: () -> Unit,
    onStopHotspot: () -> Unit,
    onRequestBatteryExemption: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var storage by remember { mutableStateOf(DeviceStatus.storage()) }
    var battery by remember { mutableStateOf(DeviceStatus.battery(context)) }
    var connectedDevices by remember { mutableIntStateOf(0) }
    var now by remember { mutableStateOf(Instant.now()) }
    var backups by remember { mutableStateOf(BackupManager.listBackups(context)) }
    var autoBackup by remember { mutableStateOf(settings.autoBackupEnabled) }
    var autoStart by remember { mutableStateOf(settings.autoStartOnBoot) }
    var batteryUnrestricted by remember { mutableStateOf(isIgnoringBatteryOptimizations(context)) }
    var backgroundRestricted by remember { mutableStateOf(isBackgroundRestricted(context)) }

    LaunchedEffect(Unit) {
        while (true) {
            storage = DeviceStatus.storage()
            battery = DeviceStatus.battery(context)
            connectedDevices = ConnectedClientsTracker.countSeenWithin(Duration.ofMinutes(10))
            now = Instant.now()
            backups = BackupManager.listBackups(context)
            batteryUnrestricted = isIgnoringBatteryOptimizations(context)
            backgroundRestricted = isBackgroundRestricted(context)
            kotlinx.coroutines.delay(5_000)
        }
    }

    val lastBackupText = backups.maxByOrNull { it.lastModified() }?.let {
        DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(it.lastModified()))
    } ?: "لا توجد نسخة بعد"

    val (statusLabel, statusColor) = when (status) {
        is ServerStatus.Running -> "الخادم يعمل" to MaterialTheme.colorScheme.primary
        is ServerStatus.Starting -> "جارٍ التشغيل…" to MaterialTheme.colorScheme.tertiary
        is ServerStatus.Stopped -> "الخادم متوقف" to MaterialTheme.colorScheme.onSurfaceVariant
        is ServerStatus.Failed -> "حدث خطأ" to MaterialTheme.colorScheme.error
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("لوحة تحكم العيادة", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)

        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(statusLabel, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = statusColor)
                    if (status is ServerStatus.Failed) {
                        Text(status.message, style = MaterialTheme.typography.bodySmall)
                    } else {
                        Text("$connectedDevices جهاز استخدم النظام في آخر 10 دقائق", style = MaterialTheme.typography.bodySmall)
                    }
                }
                if (status is ServerStatus.Running || status is ServerStatus.Starting) {
                    OutlinedButton(onClick = { ClinicHostForegroundService.stop(context) }) { Text("إيقاف الخادم") }
                } else {
                    Button(onClick = { ClinicHostForegroundService.start(context) }) { Text("تشغيل الخادم") }
                }
            }
        }

        ServerLinksCard(status = status, settings = settings, arabic = true)

        SimpleHotspotCard(
            hotspotStatus = hotspotStatus,
            status = status,
            settings = settings,
            onStart = onStartHotspot,
            onStop = onStopHotspot,
        )

        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    EmojiBadge("🖨️", Color(0xFF007AFF))
                    Spacer(modifier = Modifier.width(12.dp))
                    Text("الطابعات", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                }
                PrintersSection(arabic = true)
            }
        }

        ServerUpdateSection()

        NtfyCard(settings = settings)

        RemoteControlCard(settings = settings, status = status)

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            SimpleMetricCard(
                modifier = Modifier.weight(1f),
                label = "مدة التشغيل",
                value = if (status is ServerStatus.Running) formatUptime(Duration.between(status.startedAt, now)) else "—",
            )
            SimpleMetricCard(modifier = Modifier.weight(1f), label = "آخر نسخة احتياطية", value = lastBackupText)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            SimpleMetricCard(modifier = Modifier.weight(1f), label = "البطارية", value = "${battery.percent}%")
            SimpleMetricCard(modifier = Modifier.weight(1f), label = "المساحة الحرة", value = storage.freeGbText())
        }

        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text("مساحة التخزين", style = MaterialTheme.typography.bodyMedium, modifier = Modifier.align(Alignment.Start))
                StorageGauge(usedPercent = storage.usedPercent)
                Text(
                    "${storage.freeGbText()} متاحة من ${storage.totalGbText()}",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        }

        if (!batteryUnrestricted || backgroundRestricted) {
            ElevatedCard(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("إعدادات الطاقة", fontWeight = FontWeight.Bold)
                    if (!batteryUnrestricted) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    "⚠ غير محمي من إيقاف البطارية",
                                    fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.error,
                                )
                                Text(
                                    "قد يوقف النظام الخادم بعد مدة من إغلاق الشاشة، فينقطع الاتصال عن كل الأجهزة",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                            }
                            Button(onClick = onRequestBatteryExemption) { Text("إصلاح") }
                        }
                    }
                    if (backgroundRestricted) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    "⚠ النشاط في الخلفية مقيّد",
                                    fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.error,
                                )
                                Text(
                                    "افتح إعدادات التطبيق ثم البطارية واختر \"غير مقيّد\"",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                            }
                            OutlinedButton(onClick = { openAppSettings(context) }) { Text("فتح") }
                        }
                    }
                }
            }
        }

        if (status is ServerStatus.Running && status.lanAddresses.isNotEmpty()) {
            ElevatedCard(modifier = Modifier.fillMaxWidth()) {
                Row(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    QrCode(content = "http://${status.lanAddresses.first()}:${status.port}", sizeDp = 96)
                    Spacer(modifier = Modifier.width(16.dp))
                    Column {
                        Text("ربط جهاز جديد", fontWeight = FontWeight.Bold)
                        Text(
                            "افتح تطبيق العيادة على أي هاتف واطلب منه مسح هذا الرمز — لا حاجة لكتابة أي عنوان",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        }

        ElevatedCard(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("الأتمتة", fontWeight = FontWeight.Bold)
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("نسخ احتياطي تلقائي يوميًا")
                        Text("يحفظ بيانات العيادة كل يوم دون تدخل منك", style = MaterialTheme.typography.bodySmall)
                    }
                    Switch(
                        checked = autoBackup,
                        onCheckedChange = { checked ->
                            autoBackup = checked
                            settings.autoBackupEnabled = checked
                            if (checked) BackupWorker.schedule(context) else BackupWorker.cancel(context)
                        },
                    )
                }
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("تشغيل تلقائي عند فتح الجهاز")
                        Text("لا حاجة للدخول إلى التطبيق كل صباح", style = MaterialTheme.typography.bodySmall)
                    }
                    Switch(checked = autoStart, onCheckedChange = { autoStart = it; settings.autoStartOnBoot = it })
                }
            }
        }
    }
}

@Composable
private fun SimpleMetricCard(label: String, value: String, modifier: Modifier = Modifier) {
    ElevatedCard(modifier = modifier) {
        Column(modifier = Modifier.padding(12.dp)) {
            Text(label, style = MaterialTheme.typography.bodySmall)
            Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun StorageGauge(usedPercent: Int, sizeDp: Int = 120) {
    val trackColor = MaterialTheme.colorScheme.surfaceVariant
    val valueColor = MaterialTheme.colorScheme.primary
    Box(contentAlignment = Alignment.Center, modifier = Modifier.size(sizeDp.dp)) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val strokeWidth = size.minDimension * 0.14f
            drawArc(
                color = trackColor,
                startAngle = -90f,
                sweepAngle = 360f,
                useCenter = false,
                style = Stroke(width = strokeWidth, cap = StrokeCap.Round),
            )
            drawArc(
                color = valueColor,
                startAngle = -90f,
                sweepAngle = 360f * usedPercent.coerceIn(0, 100) / 100f,
                useCenter = false,
                style = Stroke(width = strokeWidth, cap = StrokeCap.Round),
            )
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("$usedPercent%", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Text("مستخدمة", style = MaterialTheme.typography.bodySmall)
        }
    }
}

private fun formatUptime(duration: Duration): String {
    // toMinutesPart() (Java 9+) isn't in every device's java.time backport — this Q2i's
    // core-oj.jar throws NoSuchMethodError on it despite exposing Duration itself. toHours()/
    // toMinutes() have been available since Duration was introduced, so stick to those.
    val hours = duration.toHours()
    val minutes = duration.toMinutes() % 60
    return if (hours > 0) "$hours س $minutes د" else "$minutes د"
}

/**
 * Lets the tablet's owner pick the hotspot's own name/password instead of Android's randomly
 * generated one — easier for clinic staff to recognize and type on other devices. Only takes
 * effect on API 30+ ([HotspotManager.supportsCustomCredentials]); older devices keep Android's
 * auto-generated credentials regardless of what's saved here.
 */
@Composable
private fun HotspotCredentialsSection(settings: ServerSettingsStore, enabled: Boolean) {
    var ssid by remember { mutableStateOf(settings.hotspotSsid ?: "") }
    var password by remember { mutableStateOf(settings.hotspotPassword ?: "") }

    if (!HotspotManager.supportsCustomCredentials()) {
        Text(
            "This device's Android version doesn't support choosing a custom hotspot name or " +
                "password — it will keep using one Android generates automatically.",
            style = MaterialTheme.typography.bodySmall,
        )
        return
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            "Optional — leave blank to let Android generate a name/password automatically. Some phones don't let apps choose them; then Android's own name/password are used and shown below.",
            style = MaterialTheme.typography.bodySmall,
        )
        OutlinedTextField(
            value = ssid,
            onValueChange = { ssid = it },
            label = { Text("Hotspot name") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = password,
            onValueChange = { password = it },
            label = { Text("Hotspot password (8-63 characters)") },
            singleLine = true,
            enabled = enabled,
            modifier = Modifier.fillMaxWidth(),
        )
        if (!enabled) {
            Text("Stop the hotspot first to change these.", style = MaterialTheme.typography.bodySmall)
        }
        Button(
            enabled = enabled,
            onClick = {
                settings.hotspotSsid = ssid.trim().takeIf { it.isNotEmpty() }
                settings.hotspotPassword = password.trim().takeIf { it.isNotEmpty() }
            },
        ) { Text("Save hotspot name/password") }
    }
}

@Composable
private fun HotspotSection(hotspotStatus: HotspotState, onStart: () -> Unit, onStop: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(onClick = onStart, enabled = hotspotStatus is HotspotState.Off || hotspotStatus is HotspotState.Failed) {
                Text("Start local hotspot")
            }
            OutlinedButton(onClick = onStop, enabled = hotspotStatus is HotspotState.On || hotspotStatus is HotspotState.Starting) {
                Text("Stop hotspot")
            }
        }
        when (hotspotStatus) {
            is HotspotState.Starting -> Text("Starting…", style = MaterialTheme.typography.bodyMedium)
            is HotspotState.On -> {
                CopyableValue(hotspotStatus.ssid, label = "Network")
                CopyableValue(hotspotStatus.password, label = "Password")
                hotspotStatus.note?.let {
                    Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.tertiary)
                }
                Text(
                    "Scan with any camera to join this Wi-Fi network directly:",
                    style = MaterialTheme.typography.bodySmall,
                )
                QrCode(content = "WIFI:T:WPA;S:${hotspotStatus.ssid};P:${hotspotStatus.password};;", sizeDp = 160)
            }
            is HotspotState.Failed -> Text(
                "Could not start hotspot: ${hotspotStatus.reason}",
                color = MaterialTheme.colorScheme.error,
            )
            is HotspotState.Off -> {}
        }
    }
}

/**
 * Surfaces whether Tailscale is installed and connected, without leaving this dashboard —
 * [TailscaleStatus.connectedAddress] is what a remote device should type into clinic-app's own
 * "Find server" manual-entry field (see login_screen.dart), so showing it here saves a trip to
 * Tailscale's own app just to read it off its device list.
 */
@Composable
private fun RemoteAccessSection(settings: ServerSettingsStore) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var installed by remember { mutableStateOf(TailscaleStatus.isInstalled(context)) }
    var address by remember { mutableStateOf(TailscaleStatus.connectedAddress()) }

    LaunchedEffect(Unit) {
        while (true) {
            installed = TailscaleStatus.isInstalled(context)
            address = TailscaleStatus.connectedAddress()
            kotlinx.coroutines.delay(3_000)
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        when {
            !installed -> {
                Text(
                    "⚠ Tailscale is not installed on this device",
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.error,
                )
                Text(
                    "1. Install Tailscale (free) below\n" +
                        "2. Open it and sign in with any Google/Microsoft/email account\n" +
                        "3. Install Tailscale on the remote device too, signed in with the SAME account\n" +
                        "4. Come back here for the address to enter on that remote device",
                    style = MaterialTheme.typography.bodySmall,
                )
                Button(onClick = { TailscaleStatus.openInPlayStore(context) }) { Text("Install Tailscale") }
            }
            address == null -> {
                Text(
                    "⚠ Installed, but not connected right now",
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.error,
                )
                Text(
                    "Open Tailscale and make sure it's signed in and the switch at the top is on.",
                    style = MaterialTheme.typography.bodySmall,
                )
                Button(onClick = { TailscaleStatus.openApp(context) }) { Text("Open Tailscale") }
            }
            else -> {
                Text(
                    "✓ Connected",
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary,
                )
                Text(
                    "On the remote device's clinic-app, tap \"Find server\" → \"Enter address " +
                        "manually\" and type:",
                    style = MaterialTheme.typography.bodySmall,
                )
                CopyableValue("http://$address:${settings.port}")
            }
        }

        if (installed && TailscaleStatus.isAccessibilityServiceDeclared(context)) {
            HorizontalDivider()
            AutoReconnectSection()
        }
    }
}

/**
 * Android's own "Always-on VPN" toggle — the OS-native fix for this — is locked out by the
 * manufacturer on this hardware (confirmed directly in Settings → Network → VPN → Tailscale →
 * edit: both switches there are greyed out). This accessibility service is the fallback: see
 * [TailscaleReconnectAccessibilityService]'s own doc comment for why it's the only remaining
 * lever, and why it's scoped so it can only ever act on Tailscale's own screen.
 */
@Composable
private fun AutoReconnectSection() {
    val context = androidx.compose.ui.platform.LocalContext.current
    var enabled by remember { mutableStateOf(TailscaleStatus.isAccessibilityServiceEnabled(context)) }

    LaunchedEffect(Unit) {
        while (true) {
            enabled = TailscaleStatus.isAccessibilityServiceEnabled(context)
            kotlinx.coroutines.delay(3_000)
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Auto-reconnect after reboot", fontWeight = FontWeight.Bold)
        Text(
            "Android's own \"Always-on VPN\" setting — the normal fix for this — is disabled by " +
                "this tablet's manufacturer, so Tailscale needs one manual tap after every " +
                "reboot to reconnect. This lets a background accessibility service do that tap " +
                "for you: it only ever reads Tailscale's own screen and taps its \"Connect\" " +
                "button, nothing else.",
            style = MaterialTheme.typography.bodySmall,
        )
        if (enabled) {
            Text("✓ Enabled", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
        } else {
            Button(onClick = { TailscaleStatus.openAccessibilitySettings(context) }) {
                Text("Enable auto-reconnect")
            }
            Text(
                "Opens Settings → Accessibility. Find \"Clinic Host\" and turn it on there.",
                style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

/**
 * The switch and live status of the outgoing tunnel that exposes the API on the internet
 * ([com.clinichost.app.service.PublicTunnel]). Shows the public address clients should use once connected.
 */
@Composable
private fun PublicAccessSection(settings: ServerSettingsStore) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var enabled by remember { mutableStateOf(settings.tunnelEnabled) }
    var configured by remember { mutableStateOf(settings.tunnelConfig() != null) }
    val status by PublicTunnelHost.status.collectAsState()

    LaunchedEffect(Unit) {
        while (true) {
            // A setup dropped into the app's files folder is picked up on the next server start; refresh what we show.
            configured = settings.tunnelConfig() != null
            kotlinx.coroutines.delay(3_000)
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (!configured) {
            Text(
                "Not set up on this tablet yet. Import the tunnel setup file (tunnel-import.json), then start the server.",
                style = MaterialTheme.typography.bodySmall,
            )
            return@Column
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Switch(
                checked = enabled,
                onCheckedChange = {
                    enabled = it
                    settings.tunnelEnabled = it
                    PublicTunnelHost.sync(context)
                },
            )
            Text(if (enabled) "On" else "Off", fontWeight = FontWeight.Bold)
        }
        if (enabled) {
            when (val s = status) {
                TunnelStatus.Off -> Text("Starts with the server.", style = MaterialTheme.typography.bodySmall)
                TunnelStatus.Connecting -> Text("Connecting…", style = MaterialTheme.typography.bodySmall)
                is TunnelStatus.Connected -> {
                    Text("✓ Connected", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold)
                    settings.tunnelPublicUrl?.let {
                        Text("On the internet, type this address in clinic-app:", style = MaterialTheme.typography.bodySmall)
                        CopyableValue(it, style = MaterialTheme.typography.titleMedium)
                    }
                }
                is TunnelStatus.Waiting -> {
                    Text(
                        "Not connected (${s.reason}). Trying again in ${s.retryInSeconds} s. The local network is not affected.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    OutlinedButton(onClick = { PublicTunnelHost.retryNow() }) { Text("Try now") }
                }
            }
        }
    }
}

@Composable
private fun SmsTestSection(result: SmsResult?, onSend: (phone: String, message: String) -> Unit) {
    var phone by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("This is a test reminder from Clinic Host.") }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(
            value = phone,
            onValueChange = { phone = it },
            label = { Text("Phone number (with country code)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = message,
            onValueChange = { message = it },
            label = { Text("Message") },
            modifier = Modifier.fillMaxWidth(),
        )
        Button(onClick = { onSend(phone, message) }, enabled = phone.isNotBlank() && message.isNotBlank()) {
            Text("Send test SMS")
        }
        when (result) {
            is SmsResult.Sent -> Text(
                "Handed to the radio successfully. Delivery still depends on carrier/SIM status.",
                color = MaterialTheme.colorScheme.primary,
            )
            is SmsResult.Failed -> Text("Failed: ${result.reason}", color = MaterialTheme.colorScheme.error)
            null -> {}
        }
    }
}

@Composable
private fun BackupSection(enabled: Boolean) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var backups by remember { mutableStateOf(BackupManager.listBackups(context)) }
    var message by remember { mutableStateOf<String?>(null) }
    var isBusy by remember { mutableStateOf(false) }
    var confirmingRestore by remember { mutableStateOf<java.io.File?>(null) }

    fun refresh() { backups = BackupManager.listBackups(context) }

    var pickedUri by remember { mutableStateOf<android.net.Uri?>(null) }
    val pickBackup = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.OpenDocument(),
    ) { uri -> pickedUri = uri }

    pickedUri?.let { uri ->
        AlertDialog(
            onDismissRequest = { pickedUri = null },
            title = { Text("Replace current data?") },
            text = { Text("Restoring this file overwrites the current database and uploaded files. This can't be undone.") },
            confirmButton = {
                TextButton(onClick = {
                    pickedUri = null
                    isBusy = true
                    message = null
                    BackupManager.restoreFromUri(context, uri).fold(
                        onSuccess = { message = "Restored. Start the server to use it. / تمت الاستعادة، شغّل السيرفر." },
                        onFailure = { e -> message = "Restore failed: ${e.message}" },
                    )
                    isBusy = false
                }) { Text("Restore") }
            },
            dismissButton = { TextButton(onClick = { pickedUri = null }) { Text("Cancel") } },
        )
    }

    confirmingRestore?.let { file ->
        AlertDialog(
            onDismissRequest = { confirmingRestore = null },
            title = { Text("Replace current data?") },
            text = { Text("Restoring \"${file.name}\" overwrites the current database and uploaded files. This can't be undone.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmingRestore = null
                    isBusy = true
                    message = null
                    BackupManager.restore(context, file).fold(
                        onSuccess = { message = "Restored from ${file.name}. Start the server to use it." },
                        onFailure = { e -> message = "Restore failed: ${e.message}" },
                    )
                    isBusy = false
                }) { Text("Restore") }
            },
            dismissButton = { TextButton(onClick = { confirmingRestore = null }) { Text("Cancel") } },
        )
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Button(
            enabled = enabled && !isBusy,
            onClick = {
                isBusy = true
                message = null
                BackupManager.backup(context).fold(
                    onSuccess = { file -> message = "Backup saved: ${file.name}" },
                    onFailure = { e -> message = "Backup failed: ${e.message}" },
                )
                refresh()
                isBusy = false
            },
        ) { Text("Backup now") }

        OutlinedButton(
            enabled = enabled && !isBusy,
            onClick = { pickBackup.launch(arrayOf("application/zip", "application/octet-stream", "*/*")) },
        ) { Text("Restore from file… / استعادة من ملف") }
        Text(
            "Each backup is also copied to Documents/AzoClinic on this phone, which survives reinstalling the app. " +
                "كل نسخة احتياطية تُنسخ أيضاً إلى مجلد Documents/AzoClinic ولا تُحذف عند إعادة تثبيت التطبيق.",
            style = MaterialTheme.typography.bodySmall,
        )

        message?.let { Text(it, style = MaterialTheme.typography.bodySmall) }

        if (backups.isEmpty()) {
            Text("No backups yet.", style = MaterialTheme.typography.bodySmall)
        } else {
            Text("Existing backups:", fontWeight = FontWeight.Bold)
            backups.forEach { file ->
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(file.name, style = MaterialTheme.typography.bodySmall)
                        Text(
                            "${DateFormat.getDateTimeInstance().format(Date(file.lastModified()))} · ${file.length() / 1024} KB",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    TextButton(
                        enabled = enabled && !isBusy,
                        onClick = { confirmingRestore = file },
                    ) { Text("Restore") }
                    TextButton(
                        enabled = !isBusy,
                        onClick = {
                            BackupManager.delete(file)
                            refresh()
                        },
                    ) { Text("Delete") }
                }
            }
        }
    }
}

@Composable
private fun DeviceStatusCard() {
    val context = androidx.compose.ui.platform.LocalContext.current
    var storage by remember { mutableStateOf(DeviceStatus.storage()) }
    var battery by remember { mutableStateOf(DeviceStatus.battery(context)) }

    LaunchedEffect(Unit) {
        while (true) {
            storage = DeviceStatus.storage()
            battery = DeviceStatus.battery(context)
            kotlinx.coroutines.delay(5_000)
        }
    }

    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Device status", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            with(DeviceStatus) {
                Text(
                    "Storage: ${storage.usedGbText()} used of ${storage.totalGbText()} " +
                        "(${storage.usedPercent}%) — ${storage.freeGbText()} free",
                )
            }
            val chargingText = when {
                battery.isCharging && battery.source != null -> "Charging (${battery.source})"
                battery.isCharging -> "Charging"
                else -> "Not charging"
            }
            Text("Battery: ${battery.percent}% — $chargingText")
        }
    }
}

@Composable
private fun StatusCard(status: ServerStatus) {
    ElevatedCard(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            when (status) {
                is ServerStatus.Stopped -> Text("Stopped", style = MaterialTheme.typography.titleMedium)
                is ServerStatus.Starting -> Text("Starting…", style = MaterialTheme.typography.titleMedium)
                is ServerStatus.Running -> {
                    Text("Running", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    if (status.lanAddresses.isEmpty()) {
                        Text("Connect to Wi-Fi to make this reachable from other devices.")
                    } else {
                        val primaryUrl = "http://${status.lanAddresses.first()}:${status.port}"
                        Text(
                            "Scan in the clinic-app settings screen to connect instantly:",
                            style = MaterialTheme.typography.bodySmall,
                        )
                        QrCode(content = primaryUrl)
                    }
                }
                is ServerStatus.Failed -> {
                    Text("Failed to start", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    Text(status.message)
                }
            }
        }
    }
}

/** Telegram-style header: the server's avatar, name, state and the start/stop button. */
@Composable
private fun ServerProfileHeader(status: ServerStatus, subtitle: String) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val running = status is ServerStatus.Running || status is ServerStatus.Starting
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .size(84.dp)
                .clip(CircleShape)
                .background(if (running) Color(0xFF0F6E5C) else MaterialTheme.colorScheme.outline),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.Favorite, contentDescription = null, tint = Color.White, modifier = Modifier.size(40.dp))
        }
        Text("Clinic Host", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            subtitle,
            style = MaterialTheme.typography.bodyMedium,
            color = if (status is ServerStatus.Failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (running) {
            OutlinedButton(onClick = { ClinicHostForegroundService.stop(context) }) { Text("Stop server") }
        } else {
            Button(onClick = { ClinicHostForegroundService.start(context) }) { Text("Start server") }
        }
    }
}

/** A rounded white block of rows, like one group in Telegram's settings. */
@Composable
private fun SettingsGroup(content: @Composable ColumnScope.() -> Unit) {
    Surface(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
    ) {
        Column(content = content)
    }
}

/** One row: a coloured rounded icon, a title with a short state line, and a chevron. */
@Composable
private fun SettingsRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    color: Color,
    title: String,
    subtitle: String?,
    showDivider: Boolean,
    onClick: () -> Unit,
) {
    Column {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = onClick)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)).background(color),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp))
            }
            Spacer(modifier = Modifier.width(14.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.bodyLarge)
                if (!subtitle.isNullOrBlank()) {
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                    )
                }
            }
            Icon(
                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (showDivider) HorizontalDivider(modifier = Modifier.padding(start = 60.dp), thickness = 0.5.dp)
    }
}

/** A section opened from the list: a top bar with a back arrow, then the section's own controls. */
@Composable
private fun SettingsPage(title: String, onBack: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
            }
            Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        }
        HorizontalDivider()
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            content = content,
        )
    }
}
