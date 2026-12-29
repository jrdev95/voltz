package app.voltz.player

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.app.UiModeManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: AppInstaller? = null
    private var typing: TvTextInput? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Lido uma vez pelo Dart ao abrir (lib/util/device.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voltz/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> result.success(
                        mapOf(
                            "isTv" to isTv(),
                            "filesDir" to filesDir.absolutePath,
                            "smallestWidth" to resources.configuration.smallestScreenWidthDp,
                        ),
                    )
                    // SENSOR: vira de lado mesmo com a rotação automática desligada.
                    "landscape" -> {
                        requestedOrientation =
                            if (call.arguments == true) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                            else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                        result.success(null)
                    }
                    "lastCrash" -> result.success(lastCrash())
                    else -> result.notImplemented()
                }
            }
        updater = AppInstaller(this, flutterEngine.dartExecutor.binaryMessenger)
        if (isTv()) typing = TvTextInput(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        updater?.close()
        updater = null
        typing?.close(tell = false)
        typing = null
        super.onDestroy()
    }

    /** O último fechamento que não foi escolha da pessoa, segundo o Android. */
    private fun lastCrash(): Map<String, Any>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val manager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        for (e in manager.getHistoricalProcessExitReasons(null, 0, 10)) {
            val why = when (e.reason) {
                ApplicationExitInfo.REASON_LOW_MEMORY -> "faltou memória"
                ApplicationExitInfo.REASON_CRASH -> "erro no app"
                ApplicationExitInfo.REASON_CRASH_NATIVE -> "erro no player ou no motor (sinal ${e.status})"
                ApplicationExitInfo.REASON_ANR -> "o app parou de responder"
                ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "uso demais do aparelho"
                ApplicationExitInfo.REASON_SIGNALED -> "encerrado pelo sistema (sinal ${e.status})"
                else -> continue
            }
            return mapOf("why" to why, "at" to e.timestamp, "mb" to e.rss / 1024)
        }
        return null
    }

    private fun isTv(): Boolean {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
