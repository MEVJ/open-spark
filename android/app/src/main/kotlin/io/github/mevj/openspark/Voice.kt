package io.github.mevj.openspark

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice as SpeechVoice
import android.view.textclassifier.TextClassificationManager
import android.view.textclassifier.TextLanguage
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.MissingResourceException
import java.util.concurrent.ExecutorService

/**
 * Dictation and reading aloud. Both use only what runs on the device: without an offline
 * recogniser or voice they report an error instead of using an online service.
 */
class Voice(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val worker: ExecutorService,
) {
    private val channel = MethodChannel(messenger, "open_spark/voice")
    private var recognizer: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null

    /** Changes with every request, so that answers to an earlier one are ignored. */
    private var speech = 0

    /** False once the user has cancelled, also while Android asks for the microphone. */
    private var wantsToListen = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "abilities" -> result.success(
                    mapOf("listen" to canListen(), "speak" to canSpeak()),
                )
                "listen" -> {
                    result.success(null)
                    wantsToListen = true
                    listen()
                }
                "stopListening" -> {
                    result.success(null)
                    recognizer?.stopListening() ?: ended()
                }
                "cancelListening" -> {
                    closeRecognizer()
                    result.success(null)
                }
                "downloadLanguage" -> {
                    downloadLanguage()
                    result.success(null)
                }
                "speak" -> {
                    result.success(null)
                    speak(call.arguments<List<String>>()!!)
                }
                "stopSpeaking" -> {
                    speech++
                    tts?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        closeRecognizer()
        speech++
        tts?.shutdown()
        tts = null
    }

    // Dictation

    private fun canListen() =
        Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun ended(error: String? = null) {
        closeRecognizer()
        channel.invokeMethod("ended", error)
    }

    private fun closeRecognizer() {
        wantsToListen = false
        recognizer?.destroy()
        recognizer = null
    }

    private fun listen() {
        if (Build.VERSION.SDK_INT < 31 || !canListen()) return ended("failed")
        val permission = Manifest.permission.RECORD_AUDIO
        if (activity.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(arrayOf(permission), PERMISSION_REQUEST)
            return
        }
        recognizer?.destroy()
        val created = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        recognizer = created
        created.setRecognitionListener(Listener(created))
        if (Build.VERSION.SDK_INT < 33) {
            created.startListening(intentFor(Locale.getDefault().toLanguageTag()))
            return
        }
        findLanguage(created) { installed, _ ->
            if (recognizer === created) {
                if (installed == null) {
                    ended("language")
                } else {
                    created.startListening(intentFor(installed))
                }
            }
        }
    }

    fun onPermission(granted: Boolean) {
        if (!wantsToListen) return
        if (granted) listen() else ended("denied")
    }

    /** The installed language closest to the device's, and the closest that can be downloaded. */
    @RequiresApi(33)
    private fun findLanguage(from: SpeechRecognizer, found: (String?, String?) -> Unit) {
        val wanted = Locale.getDefault()
        val tag = wanted.toLanguageTag()
        fun closest(tags: List<String>): String? {
            val same = tags.filter { Locale.forLanguageTag(it).language == wanted.language }
            return same.firstOrNull { it.equals(tag, ignoreCase = true) }
                ?: same.firstOrNull { it == "en-US" }
                ?: same.firstOrNull()
        }
        from.checkRecognitionSupport(
            intentFor(tag),
            activity.mainExecutor,
            object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) = found(
                    closest(support.installedOnDeviceLanguages),
                    closest(support.supportedOnDeviceLanguages),
                )

                // The recogniser can't say, so it has to try.
                override fun onError(error: Int) = found(tag, tag)
            },
        )
    }

    /** Android itself downloads it, after the user asked for it. */
    private fun downloadLanguage() {
        if (Build.VERSION.SDK_INT < 33 || !canListen()) return
        closeRecognizer()
        val created = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        recognizer = created
        findLanguage(created) { _, supported ->
            if (recognizer === created) {
                created.triggerModelDownload(
                    intentFor(supported ?: Locale.getDefault().toLanguageTag()),
                )
            }
        }
    }

    private fun intentFor(language: String) =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)

    private inner class Listener(private val source: SpeechRecognizer) : RecognitionListener {
        private fun heard(results: Bundle?) {
            val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
            if (recognizer === source && !text.isNullOrBlank()) channel.invokeMethod("heard", text)
        }

        override fun onPartialResults(results: Bundle?) = heard(results)

        override fun onResults(results: Bundle?) {
            heard(results)
            if (recognizer === source) ended()
        }

        override fun onError(error: Int) {
            if (recognizer !== source) return
            ended(
                when (error) {
                    // Nothing was said.
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "denied"
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                    SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "language"
                    else -> "failed"
                },
            )
        }

        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(level: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(type: Int, params: Bundle?) = Unit
    }

    // Reading aloud

    private fun canSpeak() = activity.packageManager
        .queryIntentServices(Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE), 0)
        .isNotEmpty()

    private fun spoken(request: Int, error: String? = null) = activity.runOnUiThread {
        if (request == speech) channel.invokeMethod("spoken", error)
    }

    private fun speak(parts: List<String>) {
        val request = ++speech
        tts?.let { return start(it, parts, request) }
        var created: TextToSpeech? = null
        created = TextToSpeech(activity) { status ->
            // Some engines answer before the constructor has returned.
            activity.window.decorView.post {
                val engine = created
                if (status != TextToSpeech.SUCCESS || engine == null) {
                    engine?.shutdown()
                    spoken(request, "failed")
                } else if (activity.isDestroyed) {
                    engine.shutdown()
                } else {
                    tts?.takeIf { it !== engine }?.shutdown()
                    tts = engine
                    if (request == speech) start(engine, parts, request)
                }
            }
        }
    }

    private fun start(engine: TextToSpeech, parts: List<String>, request: Int) = worker.execute {
        val voice = offlineVoice(engine, languageOf(parts.first()))
        activity.runOnUiThread {
            if (request == speech) {
                if (voice == null) spoken(request, "voice") else play(engine, voice, parts, request)
            }
        }
    }

    private fun play(
        engine: TextToSpeech,
        voice: SpeechVoice,
        parts: List<String>,
        request: Int,
    ) {
        engine.stop()
        engine.voice = voice
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String) = Unit

            override fun onDone(id: String) {
                if (id == "$request.${parts.lastIndex}") spoken(request)
            }

            @Deprecated("Deprecated in Java")
            override fun onError(id: String) {
                if (id.startsWith("$request.")) spoken(request, "failed")
            }
        })
        parts.forEachIndexed { index, part ->
            engine.speak(part, TextToSpeech.QUEUE_ADD, null, "$request.$index")
        }
    }

    private fun languageOf(text: String): Locale {
        val device = Locale.getDefault()
        if (Build.VERSION.SDK_INT < 29) return device
        return try {
            val found = activity.getSystemService(TextClassificationManager::class.java)
                .textClassifier.detectLanguage(TextLanguage.Request.Builder(text).build())
            if (found.localeHypothesisCount == 0) return device
            val locale = found.getLocale(0)
            if (found.getConfidenceScore(locale) < 0.5f) device else locale.toLocale()
        } catch (e: RuntimeException) {
            device
        }
    }

    private fun offlineVoice(engine: TextToSpeech, language: Locale): SpeechVoice? {
        // Some engines throw here.
        val voices = runCatching { engine.voices }.getOrNull().orEmpty()
        val usual = runCatching { engine.defaultVoice?.name }.getOrNull()
        return voices.filter {
            !it.isNetworkConnectionRequired &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty() &&
                iso3(it.locale) == iso3(language)
        }.maxWithOrNull(
            compareBy<SpeechVoice> { it.name == usual }
                .thenBy { it.locale.country == Locale.getDefault().country }
                .thenBy { it.quality }
                .thenByDescending { it.name },
        )
    }

    /** Engines name languages by two or by three letters. */
    private fun iso3(locale: Locale) = try {
        locale.isO3Language
    } catch (e: MissingResourceException) {
        locale.language
    }

    companion object {
        const val PERMISSION_REQUEST = 4102
    }
}
