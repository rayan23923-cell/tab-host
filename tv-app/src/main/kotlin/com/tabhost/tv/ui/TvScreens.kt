package com.tabhost.tv.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.tabhost.tv.discovery.DiscoveredHost
import kotlinx.coroutines.flow.Flow

@Composable
fun TvDiscoveryScreen(hosts: Flow<List<DiscoveredHost>>, onConnect: (host: String, port: Int) -> Unit) {
    val discovered by hosts.collectAsState(initial = emptyList())

    Column(Modifier.fillMaxSize().padding(32.dp)) {
        Text("جاري البحث عن محطة العيادة على الشبكة…", style = MaterialTheme.typography.headlineSmall)
        LazyColumn(Modifier.padding(top = 24.dp)) {
            items(discovered) { host ->
                Card(Modifier.padding(vertical = 8.dp)) {
                    Column(Modifier.padding(16.dp)) {
                        Text(host.name, style = MaterialTheme.typography.titleLarge)
                        Text("${host.address}:${host.port}")
                        Button(onClick = { onConnect(host.address, host.port) }) { Text("اتصال") }
                    }
                }
            }
        }
    }
}

data class NotificationItem(val title: String, val body: String, val timestamp: Long)

@Composable
fun TvNotificationsScreen(notifications: List<NotificationItem>) {
    Column(Modifier.fillMaxSize().padding(32.dp)) {
        Text("إشعارات العيادة المباشرة", style = MaterialTheme.typography.headlineSmall)
        LazyColumn(Modifier.padding(top = 24.dp)) {
            items(notifications.asReversed()) { item ->
                Card(Modifier.padding(vertical = 6.dp)) {
                    Column(Modifier.padding(16.dp)) {
                        Text(item.title, style = MaterialTheme.typography.titleMedium)
                        Text(item.body)
                    }
                }
            }
        }
    }
}
