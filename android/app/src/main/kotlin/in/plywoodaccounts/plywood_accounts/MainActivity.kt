package `in`.plywoodaccounts.plywood_accounts

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.speech.RecognizerIntent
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plywood/voice").setMethodCallHandler { call, result ->
            if (call.method == "listen") {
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
