package app.voltz.player

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Entrega o APK novo ao instalador do Android. O sistema só aceita se ele tiver
 * a mesma chave de assinatura do Voltz instalado, e pede a confirmação (na
 * primeira vez, também a permissão de instalar apps por aqui).
 */
class AppInstaller(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "voltz/update")
    private val action = activity.packageName + ".INSTALL_STATUS"

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    activity.startActivity(confirm!!)
                } catch (e: Exception) {
                    channel.invokeMethod("failed", "o Android não abriu a tela de instalação: $e")
                }
                return
            }
            when (status) {
                // Com sucesso, o Android fecha este app antes de avisar.
                PackageInstaller.STATUS_SUCCESS -> {}
                PackageInstaller.STATUS_FAILURE_ABORTED -> channel.invokeMethod("canceled", null)
                PackageInstaller.STATUS_FAILURE_STORAGE -> channel.invokeMethod("failed", "no space left")
                PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                    channel.invokeMethod("failed", "assinatura diferente da instalada")
                else -> channel.invokeMethod(
                    "failed",
                    "instalação recusada: " + intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE),
                )
            }
        }
    }

    init {
        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= 33) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(receiver, filter)
        }
        channel.setMethodCallHandler { call, result ->
            if (call.method != "install") return@setMethodCallHandler result.notImplemented()
            val file = File(call.arguments as String)
            // Copiar dezenas de MB travaria a tela: fica fora da thread principal.
            thread {
                try {
                    commit(file)
                    activity.runOnUiThread { result.success(null) }
                } catch (e: Exception) {
                    activity.runOnUiThread { result.error("install", e.toString(), null) }
                }
            }
        }
    }

    private fun commit(file: File) {
        val installer = activity.packageManager.packageInstaller
        // Sessões que ficaram pela metade ocupam espaço.
        installer.mySessions.forEach { runCatching { installer.abandonSession(it.sessionId) } }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(file.length())
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            file.inputStream().use { input ->
                session.openWrite("voltz.apk", 0, file.length()).use { output ->
                    input.copyTo(output)
                    session.fsync(output)
                }
            }
            // O instalador preenche o resultado: por isso precisa ser alterável.
            val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val status = PendingIntent.getBroadcast(
                activity,
                id,
                Intent(action).setPackage(activity.packageName),
                PendingIntent.FLAG_UPDATE_CURRENT or mutable,
            )
            session.commit(status.intentSender)
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        activity.unregisterReceiver(receiver)
    }
}
