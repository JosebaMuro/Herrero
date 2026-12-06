package es.herrero.herrero

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Dictado por voz con el reconocedor del sistema (canal herrero/voz).
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private val speechCode = 4711

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "herrero/voz").setMethodCallHandler { call, result ->
            if (call.method != "dictar") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            pending?.error("cancelado", "Otro dictado en curso", null)
            pending = result
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, call.argument<String>("idioma") ?: "es-ES")
                putExtra(RecognizerIntent.EXTRA_PROMPT, call.argument<String>("aviso") ?: "")
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            try {
                startActivityForResult(intent, speechCode)
            } catch (e: ActivityNotFoundException) {
                pending = null
                result.error("sin_voz", "Este móvil no tiene reconocimiento de voz (instala Google o el teclado con micrófono).", null)
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == speechCode) {
            val r = pending
            pending = null
            val text = if (resultCode == Activity.RESULT_OK)
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            r?.success(text)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
