package com.tabhost.client

import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.layout.padding
import androidx.lifecycle.lifecycleScope
import com.tabhost.client.discovery.NsdDiscovery
import com.tabhost.client.ui.ClientAppointmentsScreen
import com.tabhost.client.ui.ClientChatScreen
import com.tabhost.client.ui.ClientFilesScreen
import com.tabhost.client.ui.ClientPatientsScreen
import com.tabhost.client.ui.ClientSession
import com.tabhost.client.ui.DiscoveryScreen
import java.io.File
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {

    private var session: ClientSession? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val discovery = NsdDiscovery(applicationContext)

        setContent {
            var connected by remember { mutableStateOf(session) }

            MaterialTheme {
                Surface(Modifier.fillMaxSize()) {
                    val current = connected
                    if (current == null) {
                        DiscoveryScreen(hosts = discovery.discover()) { host, port ->
                            val newSession = ClientSession(host, port, Build.MODEL ?: "جهاز الطاقم", lifecycleScope)
                            session = newSession
                            connected = newSession
                        }
                    } else {
                        ClientScreen(current)
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        session?.close()
        super.onDestroy()
    }
}

@Composable
private fun ClientScreen(session: ClientSession) {
    var tab by remember { mutableIntStateOf(0) }
    val titles = listOf("المرضى", "المواعيد", "الرسائل", "الملفات")
    val context = LocalContext.current
    val coroutineScope = rememberCoroutineScope()

    val pickFileLauncher = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        val resolver = context.contentResolver
        val name = queryDisplayName(context, uri) ?: "upload"
        val mime = resolver.getType(uri) ?: "application/octet-stream"
        val bytes = resolver.openInputStream(uri)?.use { it.readBytes() }
        if (bytes != null) session.uploadFile(name, mime, bytes)
    }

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
                0 -> ClientPatientsScreen(session)
                1 -> ClientAppointmentsScreen(session)
                2 -> ClientChatScreen(session)
                else -> ClientFilesScreen(
                    session = session,
                    onUploadClick = { pickFileLauncher.launch("*/*") },
                    onDownloadClick = { fileId, fileName ->
                        coroutineScope.launch {
                            val bytes = session.downloadFile(fileId)
                            val dir = context.getExternalFilesDir(null)
                            File(dir, fileName).writeBytes(bytes)
                        }
                    },
                )
            }
        }
    }
}

private fun queryDisplayName(context: android.content.Context, uri: Uri): String? {
    var cursor: Cursor? = null
    return try {
        cursor = context.contentResolver.query(uri, null, null, null, null)
        val nameIndex = cursor?.getColumnIndex(OpenableColumns.DISPLAY_NAME) ?: -1
        if (cursor != null && nameIndex >= 0 && cursor.moveToFirst()) cursor.getString(nameIndex) else null
    } finally {
        cursor?.close()
    }
}
