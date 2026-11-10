package `in`.plywoodaccounts.plywood_accounts

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plywood/voice").setMethodCallHandler { call, result ->
            if (call.method == "listen") {
                pending?.success(null)
                pending = null
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("lang") ?: "en-IN")
                intent.putExtra(RecognizerIntent.EXTRA_PROMPT, call.argument<String>("prompt") ?: "Speak now")
                intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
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
            val text = if (resultCode == Activity.RESULT_OK) data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            r?.success(text)
        }
    }
}
