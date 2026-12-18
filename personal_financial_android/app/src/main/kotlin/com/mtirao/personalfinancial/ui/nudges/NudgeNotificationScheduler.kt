package com.mtirao.personalfinancial.ui.nudges

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.mtirao.personalfinancial.MainActivity
import com.mtirao.personalfinancial.R
import com.mtirao.personalfinancial.core.model.NudgeTriggerTime
import com.mtirao.personalfinancial.data.AppPreferences
import com.mtirao.personalfinancial.data.QuickActionCenter
import com.mtirao.personalfinancial.data.ScheduledNudgePrefs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

sealed interface NudgeNotificationStatus {
    data object Unknown : NudgeNotificationStatus
    data object NotScheduled : NudgeNotificationStatus
    data object PermissionDenied : NudgeNotificationStatus
    data class Armed(val schedule: String, val nextFireEpochMs: Long) : NudgeNotificationStatus
}

/**
 * Schedules the native weekly preventive nudge notification on Android via [AlarmManager]
 * and [NotificationManager] (mirrors iOS `NudgeNotificationScheduler.swift`).
 */
class NudgeNotificationScheduler(
    private val context: Context,
    private val preferences: AppPreferences,
) {
    private val _status = MutableStateFlow<NudgeNotificationStatus>(NudgeNotificationStatus.Unknown)
    val status: StateFlow<NudgeNotificationStatus> = _status.asStateFlow()

    init {
        ensureNotificationChannel(context)
    }

    fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    suspend fun refreshStatus() {
        if (!hasNotificationPermission()) {
            _status.value = NudgeNotificationStatus.PermissionDenied
            return
        }
        val stored = preferences.getScheduledNudge()
        if (stored != null) {
            val trigger = NudgeTriggerTime(stored.day, stored.hour, stored.minute)
            _status.value = NudgeNotificationStatus.Armed(
                schedule = trigger.displaySchedule,
                nextFireEpochMs = stored.nextFireEpochMs,
            )
        } else {
            _status.value = NudgeNotificationStatus.NotScheduled
        }
    }

    suspend fun scheduleWeeklyNudge(trigger: NudgeTriggerTime, message: String): Boolean {
        if (!hasNotificationPermission()) {
            _status.value = NudgeNotificationStatus.PermissionDenied
            return false
        }
        val dayOfWeek = trigger.dayOfWeek ?: return false
        val nextFire = nextOccurrenceMillis(dayOfWeek, trigger.hour, trigger.minute)
        scheduleAlarm(context, nextFire, trigger.day, trigger.hour, trigger.minute, message)
        preferences.setScheduledNudge(
            ScheduledNudgePrefs(
                day = trigger.day,
                hour = trigger.hour,
                minute = trigger.minute,
                message = message,
                nextFireEpochMs = nextFire,
            )
        )
        _status.value = NudgeNotificationStatus.Armed(trigger.displaySchedule, nextFire)
        return true
    }

    suspend fun cancelScheduledNudge() {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        am?.cancel(alarmPendingIntent(context, "", 0, 0, ""))
        preferences.setScheduledNudge(null)
        refreshStatus()
    }

    companion object {
        const val CHANNEL_ID = "weekly_spending_nudges"
        const val ACTION_WEEKLY_NUDGE = "com.mtirao.personalfinancial.ACTION_WEEKLY_NUDGE"
        const val ACTION_DISMISS_NUDGE = "com.mtirao.personalfinancial.ACTION_DISMISS_NUDGE"
        const val EXTRA_MESSAGE = "extra_message"
        const val EXTRA_DAY = "extra_day"
        const val EXTRA_HOUR = "extra_hour"
        const val EXTRA_MINUTE = "extra_minute"
        const val NOTIFICATION_ID = 4101
        private const val REQUEST_CODE = 4101

        fun ensureNotificationChannel(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Spending Nudges",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Weekly preventive reminders before peak impulse spending windows."
            }
            nm.createNotificationChannel(channel)
        }

        fun nextOccurrenceMillis(dayOfWeek: DayOfWeek, hour: Int, minute: Int): Long {
            val now = LocalDateTime.now()
            var next = now.with(TemporalAdjusters.nextOrSame(dayOfWeek))
                .withHour(hour)
                .withMinute(minute)
                .withSecond(0)
                .withNano(0)
            if (!next.isAfter(now)) {
                next = next.plusWeeks(1)
            }
            return next.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        }

        fun scheduleAlarm(
            context: Context,
            triggerAtMillis: Long,
            day: String,
            hour: Int,
            minute: Int,
            message: String,
        ) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pi = alarmPendingIntent(context, day, hour, minute, message)
            am.setInexactRepeating(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                AlarmManager.INTERVAL_DAY * 7,
                pi,
            )
        }

        private fun alarmPendingIntent(
            context: Context,
            day: String,
            hour: Int,
            minute: Int,
            message: String,
        ): PendingIntent {
            val intent = Intent(context, NudgeAlarmReceiver::class.java).apply {
                action = ACTION_WEEKLY_NUDGE
                putExtra(EXTRA_DAY, day)
                putExtra(EXTRA_HOUR, hour)
                putExtra(EXTRA_MINUTE, minute)
                putExtra(EXTRA_MESSAGE, message)
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}

class NudgeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            NudgeNotificationScheduler.ACTION_DISMISS_NUDGE -> {
                NotificationManagerCompat.from(context).cancel(NudgeNotificationScheduler.NOTIFICATION_ID)
            }
            Intent.ACTION_BOOT_COMPLETED -> {
                val pendingResult = goAsync()
                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        val prefs = AppPreferences(context.applicationContext)
                        val saved = prefs.getScheduledNudge()
                        if (saved != null) {
                            val trigger = NudgeTriggerTime(saved.day, saved.hour, saved.minute)
                            val dow = trigger.dayOfWeek
                            if (dow != null) {
                                val nextFire = NudgeNotificationScheduler.nextOccurrenceMillis(dow, saved.hour, saved.minute)
                                NudgeNotificationScheduler.scheduleAlarm(
                                    context.applicationContext,
                                    nextFire,
                                    saved.day,
                                    saved.hour,
                                    saved.minute,
                                    saved.message,
                                )
                            }
                        }
                    } finally {
                        pendingResult.finish()
                    }
                }
            }
            NudgeNotificationScheduler.ACTION_WEEKLY_NUDGE -> {
                NudgeNotificationScheduler.ensureNotificationChannel(context)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    return
                }
                val message = intent.getStringExtra(NudgeNotificationScheduler.EXTRA_MESSAGE)
                    ?: "Pause for a moment before making an impulse purchase."

                val openIntent = Intent(context, MainActivity::class.java).apply {
                    action = QuickActionCenter.ACTION_OPEN_NUDGES
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                val openPi = PendingIntent.getActivity(
                    context,
                    4102,
                    openIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )

                val dismissIntent = Intent(context, NudgeAlarmReceiver::class.java).apply {
                    action = NudgeNotificationScheduler.ACTION_DISMISS_NUDGE
                }
                val dismissPi = PendingIntent.getBroadcast(
                    context,
                    4103,
                    dismissIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )

                val notification = NotificationCompat.Builder(context, NudgeNotificationScheduler.CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_shortcut_add)
                    .setContentTitle("Spending Nudge")
                    .setContentText(message)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(message))
                    .setContentIntent(openPi)
                    .setAutoCancel(true)
                    .addAction(0, "I skipped it!", openPi)
                    .addAction(0, "Dismiss", dismissPi)
                    .build()

                NotificationManagerCompat.from(context).notify(
                    NudgeNotificationScheduler.NOTIFICATION_ID,
                    notification,
                )
            }
        }
    }
}
