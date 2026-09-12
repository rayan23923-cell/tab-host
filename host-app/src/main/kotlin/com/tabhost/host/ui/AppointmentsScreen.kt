package com.tabhost.host.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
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
import com.tabhost.host.data.entity.AppointmentEntity
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
fun AppointmentsScreen(bridge: HostBridge) {
    val appointments by bridge.repository.observeAppointments().collectAsState(initial = emptyList())
    val patients by bridge.repository.observePatients().collectAsState(initial = emptyList())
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
                bridge.addAppointment(patientId, title, System.currentTimeMillis() + 60L * 60_000)
                title = ""
                patientId = ""
            }
        }) { Text("حجز موعد (بعد ساعة)") }

        Divider(Modifier.padding(vertical = 12.dp))

        LazyColumn {
            items(appointments) { appointment: AppointmentEntity ->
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
