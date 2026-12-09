package `in`.accountingproject.accounting

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.File
import java.io.IOException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Round 9: voice input for the mic buttons. "listen" opens the phone's speech recognition ("Speak now") and
// returns the text that was heard, or null when the user cancels.
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private val voiceRequest = 4711
    // round 81: push notifications (see PushService.kt and lib/core/push.dart)
    private var pushChannel: MethodChannel? = null
    private var initialPush: Map<String, String>? = null
    // round 110: continuous dictation for the chat boxes (see lib/ui/dictation.dart)
    private var voiceChannel: MethodChannel? = null
    private var recognizer: SpeechRecognizer? = null
    private var dictating = false
    private var dictLang = "en-IN"
    private var quietTurns = 0
    private var errorTurns = 0
    private var permResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val restartHandler = Handler(Looper.getMainLooper()) // only the "listen again" steps (stop clears them)

    companion object {
        private var current: MainActivity? = null
        fun sendToDart(method: String, arg: Any?) {
            Handler(Looper.getMainLooper()).post { current?.pushChannel?.invokeMethod(method, arg) }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        initialPush = pushData(intent)
        super.onCreate(savedInstanceState)
        current = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel("orders", "Orders & approvals", NotificationManager.IMPORTANCE_HIGH)
            ch.description = "Pending Orders, SPH Orders and approvals"
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(ch)
        }
    }

    override fun onDestroy() {
        stopDictation()
        if (current === this) current = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val d = pushData(intent)
        if (d != null) pushChannel?.invokeMethod("onTap", d)
    }

    // the data of the tapped notification (type, grp, msg, page), or null for a normal start
    private fun pushData(i: Intent?): Map<String, String>? {
        val b = i?.extras ?: return null
        if (!b.containsKey("msg") && !b.containsKey("page")) return null
        val out = HashMap<String, String>()
        for (k in listOf("type", "grp", "msg", "page", "batch")) b.getString(k)?.let { out[k] = it }
        return out
    }

    private fun askNotifyPermission() {
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 4712)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Round 81: FCM token and tapped notifications. Firebase is only there when google-services.json was in the build.
        pushChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plywood/push").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitial" -> {
                        result.success(initialPush)
                        initialPush = null
                    }
                    "getToken" -> {
                        if (com.google.firebase.FirebaseApp.getApps(this).isEmpty()) {
                            result.error("NO_FIREBASE", "Firebase is not set up in this build (android/app/google-services.json missing)", null)
                        } else {
                            askNotifyPermission()
                            com.google.firebase.messaging.FirebaseMessaging.getInstance().token.addOnCompleteListener { t ->
                                if (t.isSuccessful) result.success(t.result) else result.error("NO_TOKEN", t.exception?.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Round 40: "Export PDF" saves the file straight into the phone's Downloads folder (no share sheet, no preview).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plywood/files").setMethodCallHandler { call, result ->
            if (call.method != "saveDownload") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val name = call.argument<String>("name") ?: "export.pdf"
            val bytes = call.argument<ByteArray>("bytes")
            val mime = call.argument<String>("mime") ?: "application/pdf"
            if (bytes == null) {
                result.error("NO_DATA", "Nothing to save", null)
                return@setMethodCallHandler
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues()
                    values.put(MediaStore.Downloads.DISPLAY_NAME, name)
                    values.put(MediaStore.Downloads.MIME_TYPE, mime)
                    values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    values.put(MediaStore.Downloads.IS_PENDING, 1)
                    val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IOException("Could not create the file in Downloads")
                    val out = contentResolver.openOutputStream(uri) ?: throw IOException("Could not write the file")
                    out.use { it.write(bytes) }
                    val done = ContentValues()
                    done.put(MediaStore.Downloads.IS_PENDING, 0)
                    contentResolver.update(uri, done, null, null)
                    result.success("Downloads/" + name)
                } else {
                    @Suppress("DEPRECATION")
                    val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                    dir.mkdirs()
                    val f = File(dir, name)
                    f.writeBytes(bytes)
                    result.success(f.absolutePath)
                }
            } catch (e: Exception) {
                result.error("SAVE_FAILED", e.message, null)
            }
        }
        voiceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plywood/voice")
        voiceChannel!!.setMethodCallHandler { call, result ->
            if (call.method == "dictateStart") {
                dictLang = call.argument<String>("lang") ?: "en-IN"
                try {
                    if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                        result.success("unavailable")
                    } else if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        permResult?.success("denied")
                        permResult = result
                        requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 4713)
                    } else {
                        startDictation()
                        result.success("ok")
                    }
                } catch (e: Exception) {
                    result.success("unavailable")
                }
            } else if (call.method == "dictateStop") {
                stopDictation()
                result.success(null)
            } else if (call.method == "listen") {
                pending?.success(null)
                pending = null
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("lang") ?: "en-IN")
                intent.putExtra(RecognizerIntent.EXTRA_PROMPT, call.argument<String>("prompt") ?: "Speak now")
                // round 14: up to 5 guesses come back; the app picks the one that fits the field (a number for an amount)
                intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, call.argument<String>("lang") ?: "en-IN")
                intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                try {
                    pending = result
                    startActivityForResult(intent, voiceRequest)
                } catch (e: ActivityNotFoundException) {
                    pending = null
                    result.error("NO_SPEECH", "Voice typing is not available on this phone. Install or enable the Google app.", null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4713) {
            val r = permResult
            permResult = null
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                try {
                    startDictation()
                    r?.success("ok")
                } catch (e: Exception) {
                    r?.success("unavailable")
                }
            } else {
                r?.success("denied")
            }
        }
    }

    // ── round 110: dictation – listens again after every pause until the app says stop ──
    private fun toDart(method: String, arg: String) {
        mainHandler.post { try { voiceChannel?.invokeMethod(method, arg) } catch (e: Exception) { } }
    }

    private fun startDictation() {
        stopRecognizer()
        dictating = true
        quietTurns = 0
        errorTurns = 0
        recognizer = SpeechRecognizer.createSpeechRecognizer(this).also { it.setRecognitionListener(listener) }
        listenOnce()
    }

    private fun listenOnce() {
        if (!dictating) return
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, dictLang)
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, dictLang)
        intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        intent.putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
        intent.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
        intent.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2000L)
        try {
            recognizer?.startListening(intent)
        } catch (e: Exception) {
            failDictation("Could not start the microphone. Please try again.")
        }
    }

    private fun next() {
        if (!dictating) return
        if (quietTurns >= 4) {
            stopDictation()
            toDart("dictEnd", "quiet")
            return
        }
        restartHandler.postDelayed({ if (dictating) listenOnce() }, 150)
    }

    private fun failDictation(msg: String) {
        stopDictation()
        toDart("dictError", msg)
    }

    private fun stopRecognizer() {
        val r = recognizer
        recognizer = null
        if (r != null) {
            try { r.cancel() } catch (e: Exception) { }
            try { r.destroy() } catch (e: Exception) { }
        }
    }

    private fun stopDictation() {
        dictating = false
        restartHandler.removeCallbacksAndMessages(null)
        stopRecognizer()
    }

    private fun firstText(b: Bundle?): String =
        b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull { it.isNotBlank() } ?: ""

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) { toDart("dictState", "listening") }
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
        override fun onPartialResults(partialResults: Bundle?) {
            if (!dictating) return
            val t = firstText(partialResults)
            if (t.isNotEmpty()) toDart("dictPartial", t)
        }
        override fun onResults(results: Bundle?) {
            if (!dictating) return
            val t = firstText(results)
            toDart("dictFinal", t)
            errorTurns = 0
            quietTurns = if (t.isEmpty()) quietTurns + 1 else 0
            next()
        }
        override fun onError(error: Int) {
            if (!dictating) return
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> {
                    // a pause with nothing said: keep listening (it stops itself after a few in a row)
                    toDart("dictFinal", "")
                    quietTurns++
                    next()
                }
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY, SpeechRecognizer.ERROR_CLIENT -> {
                    errorTurns++
                    if (errorTurns > 5) failDictation("Voice typing stopped. Please tap the mic again.")
                    else restartHandler.postDelayed({
                        if (dictating) {
                            try { recognizer?.cancel() } catch (e: Exception) { }
                            listenOnce()
                        }
                    }, 300)
                }
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                    failDictation("Allow the microphone for this app (phone Settings › Apps › Permissions) to speak")
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT, SpeechRecognizer.ERROR_SERVER ->
                    failDictation("Voice typing needs the internet on this phone. Please check the connection or type.")
                SpeechRecognizer.ERROR_AUDIO ->
                    failDictation("The microphone could not be opened. Please try again.")
                else -> failDictation("Voice typing stopped (code $error). Please tap the mic again or type.")
            }
        }
    }

    override fun onPause() {
        // the app goes to the background: stop listening (the words stay in the box)
        if (dictating) {
            stopDictation()
            toDart("dictEnd", "paused")
        }
        super.onPause()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == voiceRequest) {
            val r = pending
            pending = null
            val all = if (resultCode == Activity.RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS) else null
            val text = all?.filter { it.isNotBlank() }?.joinToString("\n")?.ifBlank { null }
            r?.success(text)
        }
    }
}
