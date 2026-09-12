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
    }

    override fun onDestroy() {
        ttsHelper?.shutdown()
        super.onDestroy()
    }
}

