package com.dw.scrobr

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationManagerCompat
import java.util.UUID

/** Handles "Mark watched" and "Snooze 1h" from release notifications. */
class CalendarNotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra(CalendarNotificationScheduler.EXTRA_KEY) ?: return
        val entry = CalendarNotificationStore.entries(context).firstOrNull { it.key == key }
            ?: return
        val pending = goAsync()
        Thread {
            try {
                when (intent.action) {
                    ACTION_SNOOZE -> {
                        // Re-arm the release itself: same key, title, text, ids
                        // and origin. Only the fire time moves an hour later,
                        // and a second snooze moves it again instead of using
                        // the age of the entry.
                        val at = CalendarNotificationScheduler.snooze(
                            context,
                            entry,
                            delaySeconds = SNOOZE_SECONDS,
                        )
                        NotificationLog.add(
                            context,
                            "notification",
                            "snoozed $key for 1h until ${CalendarTime.format(at)}",
                        )
                    }
                    ACTION_MARK_WATCHED -> {
                        markWatched(context, entry)
                    }
                }
                NotificationManagerCompat.from(context)
                    .cancel(CalendarNotificationStore.notificationIdFor(context, entry.key))
            } catch (error: Exception) {
                NotificationLog.add(
                    context,
                    "notification",
                    "action failed: ${error.javaClass.simpleName}",
                    "ERROR",
                )
            } finally {
                pending.finish()
            }
        }.start()
    }

    /**
     * Marks the release watched now. The outcome follows WatchMarkPlan.action:
     * 2xx and 409 (already recorded) are done and never resent; 400, 401, 403
     * and 422 post a short "not marked" notice; a retryable failure (no
     * network, timeout, 404, 429, 5xx, ...) hands the original tap time to a
     * unique WorkManager job that waits for a network and backs off. The
     * account identity is captured before the first request and carried by
     * the job, which is dropped rather than sent with another account's
     * credentials. An entry that cannot be sent at all (no ids, oversized
     * payload) posts the notice for a real release and stays quiet for test
     * notifications.
     */
    private fun markWatched(context: Context, entry: CalendarNotificationEntry) {
        val now = System.currentTimeMillis()
        val account = CalendarServerApi.accountKey(context)
        if (!WatchMarkPlan.canSend(entry)) {
            NotificationLog.add(
                context,
                "notification",
                "mark watched skipped: entry ${entry.key} has no media ids",
                "WARN",
            )
            notifyIfReal(context, entry)
            return
        }
        val payload = WatchMarkPlan.payload(entry, now)
        if (payload == null) {
            NotificationLog.add(
                context,
                "notification",
                "mark watched skipped: entry ${entry.key} payload too large",
                "ERROR",
            )
            notifyIfReal(context, entry)
            return
        }
        try {
            CalendarServerApi.request(context, "POST", "/history", payload)
            NotificationLog.add(context, "notification", "marked watched ${entry.key}")
        } catch (error: Exception) {
            val status = CalendarServerApi.httpStatus(error)
            val why = (error.message ?: error.javaClass.simpleName)
                .replace('\n', ' ')
                .take(180)
            when (WatchMarkPlan.action(status, attempt = 1)) {
                WatchMarkPlan.Action.SENT -> {
                    // 409: the server already has this play.
                    NotificationLog.add(
                        context,
                        "notification",
                        "mark watched ${entry.key} already recorded: $why",
                    )
                }
                WatchMarkPlan.Action.NOTICE -> {
                    NotificationLog.add(
                        context,
                        "notification",
                        "mark watched refused ${entry.key}: $why",
                        "WARN",
                    )
                    WatchMarkNotices.notifyNotMarked(context)
                }
                WatchMarkPlan.Action.RETRY -> {
                    WatchMarkWorker.enqueueUnsent(
                        context,
                        tag = UUID.randomUUID().toString(),
                        body = payload,
                        account = account,
                    )
                    NotificationLog.add(
                        context,
                        "notification",
                        "marked watched ${entry.key} queued for retry: $why",
                        "WARN",
                    )
                }
            }
        }
    }

    private fun notifyIfReal(context: Context, entry: CalendarNotificationEntry) {
        if (entry.origin == CalendarNotificationStore.ORIGIN_TEST) return
        WatchMarkNotices.notifyNotMarked(context)
    }

    companion object {
        const val ACTION_MARK_WATCHED = "com.dw.scrobr.MARK_WATCHED"
        const val ACTION_SNOOZE = "com.dw.scrobr.SNOOZE"
        const val SNOOZE_SECONDS = 3600
    }
}
