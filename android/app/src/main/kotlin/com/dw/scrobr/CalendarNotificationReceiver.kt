package com.dw.scrobr

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Alarm delivery plus the system events that invalidate AlarmManager state.
 * Alarms do not survive a reboot, and date-only 09:00 slots change when the
 * phone zone or clock changes, so both paths reschedule from the store.
 */
class CalendarNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            CalendarNotificationScheduler.ALARM_ACTION -> deliver(context, intent)
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> restoreAlarms(context, "restored after ${intent.action}")
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            -> rescheduleAfterTimeChange(context, intent.action)
            else -> Unit
        }
    }

    private fun deliver(context: Context, intent: Intent) {
        val key = intent.getStringExtra(CalendarNotificationScheduler.EXTRA_KEY)
            ?: return
        val entry = CalendarNotificationStore.find(context, key)
        if (entry == null) {
            NotificationLog.add(
                context,
                "alarm",
                "fired for missing entry=$key",
                "WARN",
            )
            CalendarNotificationStore.removeScheduled(context, key)
            return
        }
        val snoozed = SnoozePlan.isSnoozed(entry)
        if (entry.firedAt != null && !snoozed) {
            NotificationLog.add(context, "alarm", "duplicate skipped key=$key")
            CalendarNotificationStore.removeScheduled(context, key)
            return
        }
        val due = if (snoozed) {
            CalendarNotificationScheduler.snoozeDue(entry)
        } else {
            entry
        }

        val test = due.origin == CalendarNotificationStore.ORIGIN_TEST
        val expected = CalendarNotificationStore.scheduled(context)[key]?.at
            ?: due.exactAt
            ?: System.currentTimeMillis()
        val lateBy = (System.currentTimeMillis() - expected).coerceAtLeast(0L)
        val posted = CalendarNotifier.post(context, due, test = test)
        CalendarNotificationStore.removeScheduled(context, key)
        if (posted) {
            if (snoozed) {
                // Store exactly the delivered row (fired, no longer snoozed):
                // it must never be scheduled again, or the notification would
                // repeat after every app start, sync and worker run.
                CalendarNotificationStore.put(
                    context,
                    SnoozePlan.deliveredStored(entry, System.currentTimeMillis()),
                )
            } else {
                CalendarNotificationStore.markFired(context, key)
            }
            NotificationLog.add(
                context,
                "alarm",
                "delivered ${due.mediaType} key=$key late=${lateBy}ms test=$test",
            )
        } else {
            NotificationLog.add(
                context,
                "alarm",
                "fired but notification was not posted key=$key late=${lateBy}ms",
                "ERROR",
            )
        }
    }

    private fun restoreAlarms(context: Context, reason: String) {
        if (!CalendarNotificationStore.enabled(context)) return
        NotificationLog.add(context, "alarm", reason)
        CalendarNotificationStore.clearScheduled(context)
        CalendarNotificationScheduler.rescheduleAll(context)
        CalendarNotificationScheduler.scheduleNext(context, append = true)
    }

    private fun rescheduleAfterTimeChange(context: Context, action: String?) {
        if (!CalendarNotificationStore.enabled(context)) return
        NotificationLog.add(
            context,
            "alarm",
            "clock/zone changed (${action ?: "unknown"}), recomputing",
        )
        CalendarNotificationScheduler.rescheduleAll(context)
    }
}
