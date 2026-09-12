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
import com.tabhost.host.data.entity.PatientEntity

@Composable
fun PatientsScreen(bridge: HostBridge) {
    val patients by bridge.repository.observePatients().collectAsState(initial = emptyList())
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }

    Column(Modifier.fillMaxWidth().padding(16.dp)) {
        Text("المرضى", style = androidx.compose.material3.MaterialTheme.typography.titleLarge)
        Row(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("الاسم") })
            OutlinedTextField(value = phone, onValueChange = { phone = it }, label = { Text("الهاتف") })
        }
        Button(onClick = {
            if (name.isNotBlank()) {
                bridge.addPatient(name, phone)
                name = ""
                phone = ""
            }
        }) { Text("إضافة مريض") }

        Divider(Modifier.padding(vertical = 12.dp))

        LazyColumn {
            items(patients) { patient: PatientEntity ->
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
                    Text(patient.fullName, style = androidx.compose.material3.MaterialTheme.typography.bodyLarge)
                    if (patient.phone.isNotBlank()) Text(patient.phone)
                }
                Divider()
            }
        }
    }
}
