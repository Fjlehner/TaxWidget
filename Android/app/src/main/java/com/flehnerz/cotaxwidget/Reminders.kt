package com.flehnerz.cotaxwidget

import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

/** Notifications about tax changes, set as alarms on the phone. Nothing is sent from a server. */
object Reminders {
    private const val CHANNEL = "changes"
    private fun saved(context: Context) = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
    private fun list(context: Context) = JSONArray(saved(context).getString("list", "[]")).objects()
    private fun time(one: JSONObject): LocalDateTime = LocalDate.parse(one.getString("day")).atTime(9, 0)

    fun areAllowed(context: Context) = context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    /** Replaces every reminder, so a new city or a rules update is picked up. */
    fun replace(context: Context, new: List<JSONObject>) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        for (one in list(context)) alarms.cancel(alarm(context, one))
        save(context, new.filter { time(it) > LocalDateTime.now() })
        schedule(context)
    }

    private fun save(context: Context, new: List<JSONObject>) = saved(context).edit().putString("list", JSONArray(new).toString()).apply()

    /** Android forgets alarms when the phone restarts, so this runs again then. */
    fun schedule(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        for (one in list(context)) {
            val time = time(one)
            when {
                time > LocalDateTime.now() -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(), alarm(context, one))
                // The phone was off at nine this morning.
                time.toLocalDate() == LocalDate.now() -> show(context, one.getString("id"))
                else -> forget(context, one.getString("id"))
            }
        }
    }

    private fun alarm(context: Context, one: JSONObject) = PendingIntent.getBroadcast(context, 0,
        Intent(context, ReminderReceiver::class.java).setData(Uri.fromParts("reminder", one.getString("id"), null)), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun forget(context: Context, id: String) = save(context, list(context).filter { it.getString("id") != id })

    fun show(context: Context, id: String) {
        val one = list(context).firstOrNull { it.getString("id") == id } ?: return
        forget(context, id)
        val center = context.getSystemService(NotificationManager::class.java)
        if (!center.areNotificationsEnabled()) return
        center.createNotificationChannel(NotificationChannel(CHANNEL, "Tax changes", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java).setAction(MainActivity.SHOW_CHANGES).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val text = one.getString("text")
        center.notify(id, 0, Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_soon).setContentTitle(one.getString("title")).setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text)).setContentIntent(open).setAutoCancel(true).build())
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) { intent.data?.schemeSpecificPart?.let { Reminders.show(context, it) } }
}

/** After a restart, an update, or a change to the clock. */
class RestartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED)) return
        Reminders.schedule(context)
        TotalsWidget.refresh(context)
    }
}
