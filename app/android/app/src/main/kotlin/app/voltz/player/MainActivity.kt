package app.voltz.player

import android.app.UiModeManager
import android.content.Context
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
                if (call.method == "info") {
                    result.success(mapOf("isTv" to isTv(), "filesDir" to filesDir.absolutePath))
                } else {
                    result.notImplemented()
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
