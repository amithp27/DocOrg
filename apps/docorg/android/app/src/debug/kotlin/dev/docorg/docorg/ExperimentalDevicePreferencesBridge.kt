package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/** Debug-wallet adapter: locale code only, never names, paths, documents or keys.
 * Opening app info does not assert that OS hibernation/archiving was disabled. */
internal class ExperimentalDevicePreferencesBridge(
    private val activity: Activity,
    private val channel: MethodChannel,
    private val io: Handler,
) : MethodChannel.MethodCallHandler {
    private val closed = AtomicBoolean(false)
    private val languages = setOf("en", "hi", "ml", "ta", "kn", "as", "bn", "gu", "ur")
    init { channel.setMethodCallHandler(this) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (closed.get()) { result.error("unavailable", "Preferences closed", null); return }
        when (call.method) {
            "readLanguage", "writeLanguage" -> {
                val code = call.arguments as? String
                if ((call.method == "readLanguage" && call.arguments != null) ||
                    (call.method == "writeLanguage" && code !in languages)) {
                    result.error("invalid", "Invalid language preference", null); return
                }
                val accepted = io.post {
                    try {
                        val hints = activity.getSharedPreferences("docsafe.interface", Activity.MODE_PRIVATE)
                        val value: Any = if (call.method == "writeLanguage") {
                            hints.edit().putString("language", code).commit()
                        } else {
                            hints.getString("language", "en").takeIf { it in languages } ?: "en"
                        }
                        activity.runOnUiThread {
                            if (!closed.get()) result.success(value)
                        }
                    } catch (_: Exception) {
                        activity.runOnUiThread {
                            if (!closed.get()) result.error("unavailable", "Preference storage unavailable", null)
                        }
                    }
                }
                if (!accepted) result.error("unavailable", "Preference worker unavailable", null)
            }
            "openAppSettings" -> {
                if (call.arguments != null) { result.error("invalid", "No settings arguments accepted", null); return }
                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", activity.packageName, null))
                try { activity.startActivity(intent); result.success(true) }
                catch (_: android.content.ActivityNotFoundException) { result.success(false) }
                catch (_: SecurityException) { result.success(false) }
            }
            else -> result.notImplemented()
        }
    }

    fun destroy() { closed.set(true); channel.setMethodCallHandler(null) }
}
