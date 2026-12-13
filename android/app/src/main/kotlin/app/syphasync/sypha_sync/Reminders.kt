package app.syphasync.sypha_sync

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!Reminders.canNotify(context)) return
        val title = intent.getStringExtra("title") ?: return
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Workflow reminders", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val destination = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE)
        manager.notify(intent.data.toString(), 0, builder
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title)
            .setContentText(intent.getStringExtra("body"))
            .setContentIntent(destination)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .build())
    }

    companion object {
        const val CHANNEL = "sypha_workflow_reminders"
    }
}

object Reminders {
    fun canNotify(context: Context): Boolean =
        (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun intent(context: Context, id: String): Intent = Intent(context, ReminderReceiver::class.java)
        .setData(Uri.parse("app.syphasync://reminder/$id"))

    fun schedule(context: Context, id: String, title: String, body: String, whenMillis: Long): Boolean {
        if (whenMillis <= System.currentTimeMillis() || !canNotify(context)) return false
        val request = intent(context, id).putExtra("title", title).putExtra("body", body)
        val alarm = PendingIntent.getBroadcast(context, 0, request, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, alarm)
        return true
    }

    fun cancel(context: Context, id: String) {
        val alarm = PendingIntent.getBroadcast(context, 0, intent(context, id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
        if (alarm != null) {
            context.getSystemService(AlarmManager::class.java).cancel(alarm)
            alarm.cancel()
        }
    }
}
