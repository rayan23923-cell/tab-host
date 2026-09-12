package com.tabhost.host

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.IBinder
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.lifecycleScope
import com.tabhost.host.server.HostForegroundService
import com.tabhost.host.ui.AppointmentsScreen
import com.tabhost.host.ui.ChatScreen
import com.tabhost.host.ui.DashboardScreen
import com.tabhost.host.ui.HostBridge
import com.tabhost.host.ui.PatientsScreen

class MainActivity : ComponentActivity() {

    private var bridge: HostBridge? = null

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val local = binder as? HostForegroundService.LocalBinder ?: return
            bridge = HostBridge(local.repository(), local.connectionHub(), lifecycleScope)
            renderContent()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            bridge = null
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        renderContent()
        bindService(Intent(this, HostForegroundService::class.java), connection, Context.BIND_AUTO_CREATE)
    }

    override fun onDestroy() {
        runCatching { unbindService(connection) }
        super.onDestroy()
    }

    private fun renderContent() {
        setContent {
            MaterialTheme {
                Surface(Modifier.fillMaxSize()) {
                    val currentBridge = bridge
                    if (currentBridge == null) {
                        Text("جاري تشغيل خادم المحطة…")
                    } else {
                        HostScreen(currentBridge)
                    }
                }
            }
        }
    }
}

@androidx.compose.runtime.Composable
private fun HostScreen(bridge: HostBridge) {
    var tab by remember { mutableIntStateOf(0) }
    val titles = listOf("اللوحة", "المرضى", "المواعيد", "الرسائل")

    Scaffold(
        bottomBar = {
            NavigationBar {
                titles.forEachIndexed { index, title ->
                    NavigationBarItem(
                        selected = tab == index,
                        onClick = { tab = index },
                        label = { Text(title) },
                        icon = {},
                    )
                }
            }
        },
    ) { padding ->
        Surface(Modifier.fillMaxSize().padding(padding)) {
            when (tab) {
                0 -> DashboardScreen(bridge)
                1 -> PatientsScreen(bridge)
                2 -> AppointmentsScreen(bridge)
                else -> ChatScreen(bridge)
            }
        }
    }
}
