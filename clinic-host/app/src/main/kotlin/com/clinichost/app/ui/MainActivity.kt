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
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clinichost.app.service.ClinicHostForegroundService
import com.clinichost.app.service.ServerSettingsStore
import com.clinichost.app.service.ServerStatus

class MainActivity : ComponentActivity() {

    private lateinit var settings: ServerSettingsStore

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = ServerSettingsStore(applicationContext)

        val notificationPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    ClinicHostScreen(settings = settings, onRequestBatteryExemption = ::requestBatteryOptimizationExemption)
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

@Composable
private fun ClinicHostScreen(settings: ServerSettingsStore, onRequestBatteryExemption: () -> Unit) {
    val status by ClinicHostForegroundService.statusFlow.collectAsState()
    val context = androidx.compose.ui.platform.LocalContext.current

    var port by remember { mutableStateOf(settings.port.toString()) }
    var adminEmail by remember { mutableStateOf(settings.adminEmail) }
    var autoStart by remember { mutableStateOf(settings.autoStartOnBoot) }
    var showAdminPassword by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("Clinic Host", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
        Text(
            "Runs the clinic-system server on this device so the Flutter clinic app can connect to it over Wi-Fi.",
            style = MaterialTheme.typography.bodyMedium,
        )

        StatusCard(status)

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(
                onClick = { ClinicHostForegroundService.start(context) },
                enabled = status is ServerStatus.Stopped || status is ServerStatus.Failed,
            ) { Text("Start server") }
            OutlinedButton(
                onClick = { ClinicHostForegroundService.stop(context) },
                enabled = status is ServerStatus.Running || status is ServerStatus.Starting,
            ) { Text("Stop server") }
        }

        HorizontalDivider()

        Text("Settings", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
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
        OutlinedTextField(
            value = adminEmail,
            onValueChange = { adminEmail = it },
            label = { Text("Admin login email") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )

        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Start automatically on boot", modifier = Modifier.weight(1f))
            Switch(checked = autoStart, onCheckedChange = { autoStart = it; settings.autoStartOnBoot = it })
        }

        Button(
            onClick = {
                port.toIntOrNull()?.let { settings.port = it }
                settings.adminEmail = adminEmail
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("Save settings") }

        HorizontalDivider()

        Text("Admin login", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        Text(
            "Generated once for this install — never the clinic-system default password. " +
                "Use it to sign in from the Flutter app the first time.",
            style = MaterialTheme.typography.bodySmall,
        )
        Text("Email: ${settings.adminEmail}")
        if (showAdminPassword) {
            Text("Password: ${settings.adminPassword}", fontWeight = FontWeight.Bold)
        }
        TextButton(onClick = { showAdminPassword = !showAdminPassword }) {
            Text(if (showAdminPassword) "Hide password" else "Show password")
        }

        HorizontalDivider()

        OutlinedButton(onClick = onRequestBatteryExemption, modifier = Modifier.fillMaxWidth()) {
            Text("Disable battery optimization for this app")
        }
        Text(
            "Recommended: without this, Android may pause the server after the screen has been " +
                "off for a while, disconnecting every device on the network.",
            style = MaterialTheme.typography.bodySmall,
        )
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
                        status.lanAddresses.forEach { address ->
                            Text("http://$address:${status.port}", fontWeight = FontWeight.Bold)
                        }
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
