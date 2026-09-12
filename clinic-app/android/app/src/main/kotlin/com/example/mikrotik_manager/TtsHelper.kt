package com.example.mikrotik_manager

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.io.File
import java.util.*
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.suspendCoroutine

class TtsHelper(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var isInitialized = false

    suspend fun initialize(): Boolean = suspendCoroutine { continuation ->
        tts = TextToSpeech(context) { status ->
            isInitialized = status == TextToSpeech.SUCCESS
            if (isInitialized) {
                tts?.language = Locale.forLanguageTag("ar")
                continuation.resume(true)
            } else {
                continuation.resume(false)
            }
        }
    }

    suspend fun synthesizeToFile(text: String, outputPath: String): Boolean = suspendCoroutine { continuation ->
        if (!isInitialized || tts == null) {
            continuation.resume(false)
            return@suspendCoroutine
        }

        val outputFile = File(outputPath)
        
        // Ensure parent directory exists
        outputFile.parentFile?.mkdirs()

        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                android.util.Log.d("TtsHelper", "Synthesis started for: $utteranceId")
            }

            override fun onDone(utteranceId: String?) {
                android.util.Log.d("TtsHelper", "Synthesis completed for: $utteranceId")
                android.util.Log.d("TtsHelper", "File exists: ${outputFile.exists()}, Size: ${outputFile.length()}")
                
                // Give it a moment to flush
                Thread.sleep(500)
                
                if (outputFile.exists() && outputFile.length() > 0) {
                    continuation.resume(true)
                } else {
                    continuation.resume(false)
                }
            }

            override fun onError(utteranceId: String?) {
                android.util.Log.e("TtsHelper", "Synthesis error for: $utteranceId")
                continuation.resume(false)
            }
        })

        val params = HashMap<String, String>()
        params[TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID] = UUID.randomUUID().toString()

        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            tts?.synthesizeToFile(text, null, outputFile, params[TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID]!!)
        } else {
            @Suppress("DEPRECATION")
            tts?.synthesizeToFile(text, params, outputPath)
        }

        if (result != TextToSpeech.SUCCESS) {
            android.util.Log.e("TtsHelper", "synthesizeToFile returned error code: $result")
            continuation.resume(false)
        }
    }

    fun shutdown() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        isInitialized = false
    }
}
