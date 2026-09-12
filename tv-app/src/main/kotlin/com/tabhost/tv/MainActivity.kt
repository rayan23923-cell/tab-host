package com.tabhost.tv

import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.lifecycleScope
import com.tabhost.shared.model.DeviceInfo
import com.tabhost.shared.model.DeviceRole
import com.tabhost.shared.protocol.WsType
import com.tabhost.tv.discovery.NsdDiscovery
import com.tabhost.tv.network.TvWsClient
import com.tabhost.tv.ui.NotificationItem
import com.tabhost.tv.ui.TvDiscoveryScreen
import com.tabhost.tv.ui.TvNotificationsScreen
import kotlinx.coroutines.launch
import java.util.UUID

class MainActivity : ComponentActivity() {

    private var wsClient: TvWsClient? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val discovery = NsdDiscovery(applicationContext)

        setContent {
            var connected by remember { mutableStateOf(false) }
            val notifications = remember { mutableStateListOf<NotificationItem>() }

            MaterialTheme {
                Surface(Modifier.fillMaxSize()) {
                    if (!connected) {
                        TvDiscoveryScreen(hosts = discovery.discover()) { host, port ->
                            connected = true
                            connect(host, port, notifications)
                        }
                    } else {
                        TvNotificationsScreen(notifications)
                    }
                }
            }
        }
    }

    private fun connect(host: String, port: Int, notifications: androidx.compose.runtime.snapshots.SnapshotStateList<NotificationItem>) {
        val device = DeviceInfo(deviceId = "tv-${UUID.randomUUID()}", displayName = Build.MODEL ?: "شاشة العيادة", role = DeviceRole.TV)
        val client = TvWsClient(host, port, device)
        wsClient = client

        lifecycleScope.launch {
            client.incoming(this).collect { envelope ->
                val item = when (envelope.type) {
                    WsType.CHAT_MESSAGE -> envelope.chatMessage?.let {
                        NotificationItem("رسالة من ${it.senderName}", it.body, it.sentAt)
                    }
                    WsType.PATIENT_UPSERT -> envelope.patient?.let {
                        NotificationItem("مريض", it.fullName, it.updatedAt)
                    }
                    WsType.APPOINTMENT_UPSERT -> envelope.appointment?.let {
                        NotificationItem("موعد", it.title, it.updatedAt)
                    }
                    WsType.FILE_ADDED -> envelope.fileMeta?.let {
                        NotificationItem("ملف جديد", it.fileName, it.uploadedAt)
                    }
                    else -> null
                }
                item?.let { notifications.add(it) }
            }
        }
    }

    override fun onDestroy() {
        wsClient?.shutdown()
        super.onDestroy()
    }
}
