package com.tabhost.client.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.tabhost.client.discovery.DiscoveredHost
import com.tabhost.shared.protocol.ApiRoutes
import kotlinx.coroutines.flow.Flow

@Composable
fun DiscoveryScreen(hosts: Flow<List<DiscoveredHost>>, onConnect: (host: String, port: Int) -> Unit) {
    val discovered by hosts.collectAsState(initial = emptyList())
    var manualAddress by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("اختر محطة العيادة", style = MaterialTheme.typography.titleLarge)
        Text("يتم البحث تلقائياً عن الأجهزة على نفس الشبكة المحلية")

        LazyColumn(Modifier.padding(vertical = 12.dp)) {
            items(discovered) { host ->
                Card(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
                    Column(Modifier.padding(12.dp)) {
                        Text(host.name, style = MaterialTheme.typography.bodyLarge)
                        Text("${host.address}:${host.port}")
                        Button(onClick = { onConnect(host.address, host.port) }) { Text("اتصال") }
                    }
                }
            }
        }

        Text("أو أدخل العنوان يدوياً:")
        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = manualAddress,
                onValueChange = { manualAddress = it },
                label = { Text("192.168.x.x") },
            )
            Button(onClick = {
                if (manualAddress.isNotBlank()) onConnect(manualAddress, ApiRoutes.DEFAULT_PORT)
            }) { Text("اتصال") }
        }
    }
}
