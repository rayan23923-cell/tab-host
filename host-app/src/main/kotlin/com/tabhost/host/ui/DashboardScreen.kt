package com.tabhost.host.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Divider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.tabhost.host.data.entity.FileEntity
import com.tabhost.shared.protocol.ApiRoutes
import java.net.NetworkInterface

@Composable
fun DashboardScreen(bridge: HostBridge) {
    val files by bridge.repository.observeFiles().collectAsState(initial = emptyList())
    val address = remember { localIpv4Address() }

    Column(Modifier.fillMaxWidth().padding(16.dp)) {
        Text("لوحة المحطة", style = MaterialTheme.typography.titleLarge)
        Text("عنوان الاتصال اليدوي (إن لم يعمل الاكتشاف التلقائي):")
        Text("http://${address ?: "?.?.?.?"}:${ApiRoutes.DEFAULT_PORT}", style = MaterialTheme.typography.bodyLarge)

        Divider(Modifier.padding(vertical = 12.dp))
        Text("الملفات المشتركة", style = MaterialTheme.typography.titleMedium)
        LazyColumn {
            items(files) { file: FileEntity ->
                Column(Modifier.padding(vertical = 6.dp)) {
                    Text(file.fileName)
                    Text("${file.sizeBytes} bytes")
                }
                Divider()
            }
        }
    }
}

private fun localIpv4Address(): String? =
    NetworkInterface.getNetworkInterfaces()?.toList()
        ?.flatMap { it.inetAddresses.toList() }
        ?.firstOrNull { !it.isLoopbackAddress && it.address.size == 4 }
        ?.hostAddress
