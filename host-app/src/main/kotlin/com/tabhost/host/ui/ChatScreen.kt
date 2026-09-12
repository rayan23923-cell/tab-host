package com.tabhost.host.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.weight
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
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
import com.tabhost.host.data.entity.ChatMessageEntity

@Composable
fun ChatScreen(bridge: HostBridge) {
    val messages by bridge.repository.observeChat().collectAsState(initial = emptyList())
    var draft by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("رسائل العيادة", style = MaterialTheme.typography.titleLarge)

        LazyColumn(Modifier.weight(1f).padding(vertical = 8.dp)) {
            items(messages) { message: ChatMessageEntity ->
                Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                    Text(message.senderName, style = MaterialTheme.typography.labelMedium)
                    Text(message.body)
                }
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                label = { Text("رسالة") },
                modifier = Modifier.weight(1f),
            )
            Button(onClick = {
                if (draft.isNotBlank()) {
                    bridge.sendChat("محطة التاب", draft)
                    draft = ""
                }
            }) { Text("إرسال") }
        }
    }
}
