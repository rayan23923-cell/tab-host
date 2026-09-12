package com.tabhost.client.ui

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
import androidx.compose.material3.Divider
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
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
fun ClientPatientsScreen(session: ClientSession) {
    val patients by session.patients.collectAsState()
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }

    Column(Modifier.fillMaxWidth().padding(16.dp)) {
        Text("المرضى", style = MaterialTheme.typography.titleLarge)
        Row(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("الاسم") })
            OutlinedTextField(value = phone, onValueChange = { phone = it }, label = { Text("الهاتف") })
        }
        Button(onClick = {
            if (name.isNotBlank()) {
                session.addPatient(name, phone)
                name = ""
                phone = ""
            }
        }) { Text("إضافة مريض") }

        Divider(Modifier.padding(vertical = 12.dp))
        LazyColumn {
            items(patients) { patient ->
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
                    Text(patient.fullName, style = MaterialTheme.typography.bodyLarge)
                    if (patient.phone.isNotBlank()) Text(patient.phone)
                }
                Divider()
            }
        }
    }
}

@Composable
fun ClientAppointmentsScreen(session: ClientSession) {
    val appointments by session.appointments.collectAsState()
    val patients by session.patients.collectAsState()
    var title by remember { mutableStateOf("") }
    var patientId by remember { mutableStateOf("") }
    val formatter = remember { SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault()) }

    Column(Modifier.fillMaxWidth().padding(16.dp)) {
        Text("المواعيد", style = MaterialTheme.typography.titleLarge)
        Row(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("العنوان") })
            OutlinedTextField(value = patientId, onValueChange = { patientId = it }, label = { Text("معرف المريض") })
        }
        Button(onClick = {
            if (title.isNotBlank() && patientId.isNotBlank()) {
                session.addAppointment(patientId, title, System.currentTimeMillis() + 60L * 60_000)
                title = ""
                patientId = ""
            }
        }) { Text("حجز موعد (بعد ساعة)") }

        Divider(Modifier.padding(vertical = 12.dp))
        LazyColumn {
            items(appointments) { appointment ->
                val patientName = patients.find { it.id == appointment.patientId }?.fullName ?: appointment.patientId
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
                    Text(appointment.title, style = MaterialTheme.typography.bodyLarge)
                    Text("$patientName - ${formatter.format(Date(appointment.startTimeMillis))}")
                    Text(appointment.status.name)
                }
                Divider()
            }
        }
    }
}

@Composable
fun ClientChatScreen(session: ClientSession) {
    val messages by session.chat.collectAsState()
    var draft by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("الرسائل", style = MaterialTheme.typography.titleLarge)
        LazyColumn(Modifier.weight(1f).padding(vertical = 8.dp)) {
            items(messages) { message ->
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
                    session.sendChat(draft)
                    draft = ""
                }
            }) { Text("إرسال") }
        }
    }
}

@Composable
fun ClientFilesScreen(
    session: ClientSession,
    onUploadClick: () -> Unit,
    onDownloadClick: (fileId: String, fileName: String) -> Unit,
) {
    val files by session.files.collectAsState()

    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("الملفات", style = MaterialTheme.typography.titleLarge)
        Button(onClick = onUploadClick, modifier = Modifier.padding(vertical = 8.dp)) { Text("رفع ملف") }
        Divider(Modifier.padding(vertical = 12.dp))
        LazyColumn {
            items(files) { file ->
                Row(
                    Modifier.fillMaxWidth().padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Column {
                        Text(file.fileName, style = MaterialTheme.typography.bodyLarge)
                        Text("${file.sizeBytes} bytes")
                    }
                    Button(onClick = { onDownloadClick(file.id, file.fileName) }) { Text("تنزيل") }
                }
                Divider()
            }
        }
    }
}
