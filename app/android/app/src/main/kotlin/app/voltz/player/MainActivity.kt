package app.voltz.player

import android.app.UiModeManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: AppInstaller? = null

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
                    else -> result.notImplemented()
                }
            }
        updater = AppInstaller(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        updater?.close()
        updater = null
        super.onDestroy()
    }

    private fun isTv(): Boolean {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
