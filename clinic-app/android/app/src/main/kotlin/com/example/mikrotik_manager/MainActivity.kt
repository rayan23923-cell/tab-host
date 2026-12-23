package com.example.mikrotik_manager

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.mikrotik_manager/tts"
    private var ttsHelper: TtsHelper? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "synthesizeToFile" -> {
                    val text = call.argument<String>("text")
                    val outputPath = call.argument<String>("outputPath")
                    
                    if (text == null || outputPath == null) {
                        result.error("INVALID_ARGS", "Text and outputPath are required", null)
                        return@setMethodCallHandler
                    }
                    
                    CoroutineScope(Dispatchers.Main).launch {
                        try {
                            // Lazy initialization
                            if (ttsHelper == null) {
                                try {
                                    ttsHelper = TtsHelper(this@MainActivity)
                                } catch (e: Exception) {
                                    result.error("TTS_INIT_FAILED", "Failed to create TtsHelper: ${e.message}", null)
                                    return@launch
                                }
                            }

                            if (ttsHelper == null) {
                                result.error("TTS_NOT_INIT", "Native TTS Helper is null", null)
                                return@launch
                            }

                            // Initialize TTS if not already done
                            val initialized = ttsHelper?.initialize() ?: false
                            
                            if (!initialized) {
                                withContext(Dispatchers.Main) {
                                    result.error("TTS_INIT_FAILED", "Failed to initialize TTS", null)
                                }
                                return@launch
                            }
                            
                            // Synthesize to file
                            val success = withContext(Dispatchers.IO) {
                                ttsHelper?.synthesizeToFile(text, outputPath) ?: false
                            }
                            
                            withContext(Dispatchers.Main) {
                                if (success) {
                                    result.success(true)
                                } else {
                                    result.error("SYNTHESIS_FAILED", "Failed to synthesize audio", null)
                                }
                            }
                        } catch (e: Exception) {
                            withContext(Dispatchers.Main) {
                                result.error("EXCEPTION", e.message, null)
                            }
                        }
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        // In-app updates: hands a downloaded, checksum-verified APK to Android's package installer.
        // The new APK is signed with the same key, so it installs over this one and keeps the data.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.mikrotik_manager/updater").setMethodCallHandler { call, result ->
            when (call.method) {
                // "server" when this APK bundles the clinic server (the default build), "clinic" for
                // the clinic-only build (see app/build.gradle.kts, AZO_EDITION).
                "edition" -> result.success(
                    try {
                        Class.forName("com.clinichost.app.ui.MainActivity")
                        "server"
                    } catch (_: ClassNotFoundException) {
                        "clinic"
                    }
                )
                // Whether the bundled server was ever opened on this device: it writes its settings
                // file the first time it runs.
                "serverUsedHere" -> result.success(
                    java.io.File(applicationInfo.dataDir, "shared_prefs/clinic_host_server_settings.xml").exists()
                )
                // Whether this device is the clinic's server: its bundled server has really been used
                // (clinic-host's ServerUse writes this file) or the standalone server app is here.
                "serverInUse" -> result.success(
                    java.io.File(filesDir, "server-in-use").exists() ||
                        try {
                            packageManager.getPackageInfo("com.clinichost.app", 0)
                            true
                        } catch (_: Exception) {
                            false
                        }
                )
                // The bundled server was handed over to the standalone server app (clinic-host's
                // ServerMove writes this file), so this device needs the clinic-only edition now.
                "serverMoved" -> result.success(java.io.File(filesDir, "server-moved-to-standalone").exists())
                // The standalone server app (Clinic Host), which runs the server apart from this app.
                "serverAppInstalled" -> result.success(
                    try {
                        packageManager.getPackageInfo("com.clinichost.app", 0)
                        true
                    } catch (_: Exception) {
                        false
                    }
                )
                // The bundled server's own screen (server edition only), where it moves to the standalone app.
                "openBundledServer" -> result.success(
                    try {
                        startActivity(android.content.Intent().setClassName(packageName, "com.clinichost.app.ui.MainActivity"))
                        true
                    } catch (_: Exception) {
                        false
                    }
                )
                "openServerApp" -> {
                    val intent = packageManager.getLaunchIntentForPackage("com.clinichost.app")
                    if (intent == null) {
                        result.success(false)
                    } else {
                        // Asks it to take over the server still bundled in this app, if there is one.
                        intent.putExtra("com.clinichost.app.extra.MOVE_FROM_CLINIC_APP", call.argument<Boolean>("move") == true)
                        intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    }
                }
                "canInstall" -> result.success(
                    android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
                )
                "openInstallSettings" -> {
                    try {
                        val intent = android.content.Intent(
                            android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            android.net.Uri.parse("package:$packageName"),
                        )
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("INVALID_ARGS", "path is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = java.io.File(path)
                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", file)
                        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.mikrotik_manager/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "openInputSettings" -> {
                    try {
                        val intent = android.content.Intent(android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS)
                        intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "openInputMethodPicker" -> {
                    try {
                        val imm = getSystemService(android.content.Context.INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager
                        imm.showInputMethodPicker()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "isAppInstalled" -> {
                    val packageName = call.argument<String>("packageName")
                    if (packageName == null) {
                        result.error("INVALID_ARGS", "Package name required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        packageManager.getPackageInfo(packageName, 0)
                        result.success(true)
                    } catch (e: android.content.pm.PackageManager.NameNotFoundException) {
                        result.success(false)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        // Android has had no way for a regular (non device-owner) app to silently join or leave a
        // specific Wi-Fi network since Android 10 — Google removed that for privacy reasons, and
        // there is no workaround short of the user being the device's MDM owner, which a clinic
        // tablet is not. The best available substitute is the system's own quick Wi-Fi picker
        // (a bottom-sheet panel, not the full Settings app) so switching to the camera network and
        // back at least never leaves this app's task. iOS does the real thing — see AppDelegate.swift.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.mikrotik_manager/wifi").setMethodCallHandler { call, result ->
            when (call.method) {
                "joinOpenNetwork", "leaveNetwork" -> {
                    try {
                        val intent = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                            android.content.Intent(android.provider.Settings.Panel.ACTION_WIFI)
                        } else {
                            android.content.Intent(android.provider.Settings.ACTION_WIFI_SETTINGS)
                        }
                        intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success("opened_panel")
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                // The camera's Wi-Fi has no internet, so Android keeps mobile data (or another
                // network) as the default and sends the camera's start command there: the camera
                // never hears it and the live view waits forever. Binding this app to the Wi-Fi
                // network that holds the camera's subnet makes new sockets use it.
                "bindCameraNetwork" -> {
                    try {
                        result.success(bindCameraNetwork(call.argument<String>("cameraIp") ?: "192.168.1.1"))
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "unbindCameraNetwork" -> {
                    try {
                        if (boundCameraNetwork != null) {
                            connectivity().bindProcessToNetwork(null)
                            boundCameraNetwork = null
                        }
                        result.success("released")
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private var boundCameraNetwork: android.net.Network? = null

    private fun connectivity() =
        getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager

    /** "bound" when the app was just moved to the camera's Wi-Fi, "already" when it was on it, "none" when no Wi-Fi holds the camera's subnet. */
    @Suppress("DEPRECATION")
    private fun bindCameraNetwork(cameraIp: String): String {
        val cm = connectivity()
        val prefix = cameraIp.substringBeforeLast('.') + "."
        val wifi = cm.allNetworks.firstOrNull { n ->
            val caps = cm.getNetworkCapabilities(n) ?: return@firstOrNull false
            if (!caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)) return@firstOrNull false
            val props = cm.getLinkProperties(n) ?: return@firstOrNull false
            props.linkAddresses.any { la ->
                val a = la.address
                a is java.net.Inet4Address && a.hostAddress?.startsWith(prefix) == true
            }
        }
        if (wifi == null) {
            if (boundCameraNetwork != null) {
                cm.bindProcessToNetwork(null)
                boundCameraNetwork = null
            }
            return "none"
        }
        if (wifi == boundCameraNetwork && cm.boundNetworkForProcess == wifi) return "already"
        cm.bindProcessToNetwork(wifi)
        boundCameraNetwork = wifi
        return "bound"
    }

    override fun onDestroy() {
        ttsHelper?.shutdown()
        super.onDestroy()
    }
}

