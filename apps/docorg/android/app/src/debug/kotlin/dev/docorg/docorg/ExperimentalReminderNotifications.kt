package dev.docorg.docorg

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.concurrent.atomic.AtomicBoolean

/** No wallet/key/file access. The OS may delay inexact reminders or suppress
 * them after force-stop/hibernation/permission revocation. In-app dates remain. */
internal object ExperimentalReminderDelivery {
    private const val CHANNEL = "docsafe.private.reminders"
    private const val STORE = "docsafe.reminders"
    private const val NOTIFICATION = 7401
    private val lock = Any()
    private fun preferences(context: Context) = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
    fun allowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        val manager = context.getSystemService(NotificationManager::class.java)
        return manager.areNotificationsEnabled() && (manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
    }
    private fun pending(context: Context): PendingIntent = PendingIntent.getBroadcast(context, 7402,
        Intent(context, ExperimentalReminderReceiver::class.java).setAction("${context.packageName}.PRIVATE_REMINDER"),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun read(context: Context): List<ExperimentalReminderRule> {
        val values = JSONArray(preferences(context).getString("rules", "[]"))
        require(values.length() <= 2241)
        return (0 until values.length()).map {
            val item = values.getJSONObject(it)
            ExperimentalReminderRule(item.getString("id"), LocalDate.parse(item.getString("first")), item.getString("repeat"))
        }
    }
    private fun schedule(context: Context, rules: List<ExperimentalReminderRule>) {
        val alarm = context.getSystemService(AlarmManager::class.java)
        alarm.cancel(pending(context))
        if (rules.isEmpty() || !allowed(context)) return
        val now = ZonedDateTime.now()
        val history = JSONObject(preferences(context).getString("delivered", "{}"))
        val next = rules.mapNotNull { rule ->
            val saved = history.optString(rule.identity, "")
            rule.nextToDeliver(now.toLocalDate(), if (saved.isEmpty()) null else LocalDate.parse(saved))
        }.minOrNull() ?: return
        var delivery = next.atTime(9, 0).atZone(ZoneId.systemDefault())
        if (!delivery.isAfter(now)) delivery = now.plusMinutes(1)
        alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, delivery.toInstant().toEpochMilli(), pending(context))
    }
    fun replace(context: Context, rules: List<ExperimentalReminderRule>) = synchronized(lock) {
        require(rules.size <= 2241 && rules.map { it.id }.toSet().size == rules.size)
        val values = JSONArray()
        rules.forEach { values.put(JSONObject().put("id", it.id).put("first", it.first.toString()).put("repeat", it.repeat)) }
        val old = JSONObject(preferences(context).getString("delivered", "{}"))
        val retained = JSONObject()
        rules.forEach { rule -> if (old.has(rule.identity)) retained.put(rule.identity, old.getString(rule.identity)) }
        check(preferences(context).edit().putString("rules", values.toString()).putString("delivered", retained.toString()).commit())
        context.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION)
        schedule(context, rules)
    }
    fun run(context: Context, deliver: Boolean) = synchronized(lock) {
        val rules = read(context)
        if (deliver && allowed(context)) {
            val today = LocalDate.now()
            val history = JSONObject(preferences(context).getString("delivered", "{}"))
            val due = rules.mapNotNull { rule ->
                val day = rule.latestDue(today) ?: return@mapNotNull null
                val previous = history.optString(rule.identity, "")
                if (previous.isNotEmpty() && LocalDate.parse(previous) >= day) null else rule to day
            }
            if (due.isNotEmpty()) {
                val manager = context.getSystemService(NotificationManager::class.java)
                manager.createNotificationChannel(NotificationChannel(CHANNEL, docSafeInterfaceText(context, R.string.docsafe_reminder_channel), NotificationManager.IMPORTANCE_DEFAULT).apply { lockscreenVisibility = Notification.VISIBILITY_SECRET })
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                val builder = Notification.Builder(context, CHANNEL)
                    .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                    .setContentTitle("DocSafe")
                    .setContentText(docSafeInterfaceText(context, R.string.docsafe_reminder_message))
                    .setVisibility(Notification.VISIBILITY_SECRET)
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                if (launch != null) builder.setContentIntent(PendingIntent.getActivity(context, 7403, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                manager.notify(NOTIFICATION, builder.build())
                due.forEach { (rule, day) -> history.put(rule.identity, day.toString()) }
                check(preferences(context).edit().putString("delivered", history.toString()).commit())
            }
        }
        schedule(context, rules)
    }
}

class ExperimentalReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT < 26) return
        if (intent.action !in setOf("${context.packageName}.PRIVATE_REMINDER", Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED)) return
        val pending = goAsync()
        Thread({
            try { ExperimentalReminderDelivery.run(context.applicationContext, intent.action == "${context.packageName}.PRIVATE_REMINDER") }
            catch (_: Exception) { /* No content logs or foreground service fallback. Retry on next app sync. */ }
            finally { pending.finish() }
        }, "DocSafeReminder").start()
    }
}

internal class ExperimentalReminderNotificationsBridge(
    private val activity: Activity,
    private val channel: MethodChannel,
    private val io: Handler,
) : MethodChannel.MethodCallHandler {
    companion object { const val REQUEST = 7404 }
    private val closed = AtomicBoolean(false)
    private var permission: MethodChannel.Result? = null
    init { channel.setMethodCallHandler(this) }
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (closed.get()) { result.error("unavailable", "Reminders closed", null); return }
        if (Build.VERSION.SDK_INT < 26) { result.success(false); return }
        when (call.method) {
            "permissionGranted", "requestPermission" -> {
                if (call.arguments != null) { result.error("invalid", "No permission arguments accepted", null); return }
                if (call.method == "permissionGranted" || ExperimentalReminderDelivery.allowed(activity) || Build.VERSION.SDK_INT < 33) {
                    result.success(ExperimentalReminderDelivery.allowed(activity)); return
                }
                if (permission != null) { result.error("busy", "Permission request active", null); return }
                permission = result
                try { activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST) }
                catch (_: Exception) { permission = null; result.success(false) }
            }
            "replaceSchedule" -> {
                val rules = try {
                    val values = call.arguments as? List<*> ?: throw IllegalArgumentException()
                    require(values.size <= 2241)
                    values.map { value ->
                        val item = value as? Map<*, *> ?: throw IllegalArgumentException()
                        require(item.keys == setOf("id", "first", "repeat"))
                        val date = item["first"] as? String ?: throw IllegalArgumentException()
                        require(Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$").matches(date))
                        ExperimentalReminderRule(item["id"] as String, LocalDate.parse(date), item["repeat"] as String)
                    }.also { require(it.map { rule -> rule.id }.toSet().size == it.size) }
                } catch (_: Exception) { result.error("invalid", "Invalid reminder schedule", null); return }
                if (!io.post {
                    try {
                        ExperimentalReminderDelivery.replace(activity.applicationContext, rules)
                        activity.runOnUiThread { if (!closed.get()) result.success(true) }
                    } catch (_: Exception) {
                        activity.runOnUiThread { if (!closed.get()) result.error("unavailable", "Reminder schedule unavailable", null) }
                    }
                }) result.error("unavailable", "Reminder worker unavailable", null)
            }
            else -> result.notImplemented()
        }
    }
    fun onPermissionResult(request: Int): Boolean {
        if (request != REQUEST) return false
        val result = permission; permission = null
        result?.success(!closed.get() && ExperimentalReminderDelivery.allowed(activity))
        return true
    }
    fun destroy() {
        closed.set(true); channel.setMethodCallHandler(null)
        permission?.error("unavailable", "Reminders closed", null); permission = null
    }
}
