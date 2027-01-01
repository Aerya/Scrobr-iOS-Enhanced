package com.dw.scrobr

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.BackoffPolicy
import androidx.work.Configuration
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * Sends a "Mark watched" tapped on a release notification, retrying when the
 * server cannot be reached. The job is unique, needs a network and backs off;
 * its input is the media ids and tap time plus the account identity, never a
 * credential. The credentials are read when the job runs and used only while
 * they still belong to the account that tapped the mark.
 */
class WatchMarkWorker(
    context: Context,
    params: WorkerParameters,
) : Worker(context, params) {
    override fun doWork(): Result {
        val context = applicationContext
        // The payload is the job's input (see enqueueUnsent); without it
        // there is nothing safe to send.
        val body = inputData.getString(KEY_BODY) ?: return Result.failure()
        val jobAccount = inputData.getString(KEY_ACCOUNT)
        val current = CalendarServerApi.accountKey(context)
        if (!WatchMarkPlan.accountMatches(jobAccount, current)) {
            // Logged out or switched: never use another account's credentials.
            NotificationLog.add(
                context,
                "worker",
                "watch mark dropped: account changed (job=${jobAccount != null})",
                "WARN",
            )
            return Result.success()
        }
        val attempt = runAttemptCount + 1
        return try {
            CalendarServerApi.request(context, "POST", "/history", body)
            NotificationLog.add(context, "worker", "watch mark sent")
            Result.success()
        } catch (error: Exception) {
            val status = CalendarServerApi.httpStatus(error)
            val why = (error.message ?: error.javaClass.simpleName)
                .replace('\n', ' ')
                .take(200)
            when (WatchMarkPlan.action(status, attempt)) {
                WatchMarkPlan.Action.SENT -> {
                    NotificationLog.add(context, "worker", "watch mark already recorded")
                    Result.success()
                }
                WatchMarkPlan.Action.NOTICE -> {
                    NotificationLog.add(
                        context,
                        "worker",
                        "watch mark not completed (attempt $attempt, HTTP $status): $why",
                        "WARN",
                    )
                    WatchMarkNotices.notifyNotMarked(context)
                    Result.failure()
                }
                WatchMarkPlan.Action.RETRY -> {
                    NotificationLog.add(
                        context,
                        "worker",
                        "watch mark retry $attempt: $why",
                        "WARN",
                    )
                    Result.retry()
                }
            }
        }
    }

    companion object {
        const val KEY_BODY = "body"
        const val KEY_ACCOUNT = "account"
        /** WorkManager caps a string put into input Data at 10 KB. */
        const val INPUT_LIMIT = 9000

        private fun workManager(context: Context): WorkManager {
            if (!WorkManager.isInitialized()) {
                WorkManager.initialize(context, Configuration.Builder().build())
            }
            return WorkManager.getInstance(context)
        }

        /** A one-off job that needs a network and backs off between tries. */
        private fun request(
            tag: String,
            data: Data,
        ): OneTimeWorkRequest {
            return OneTimeWorkRequestBuilder<WatchMarkWorker>()
                .setInputData(data)
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build(),
                )
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
                .addTag(WORK_TAG + tag)
                .build()
        }

        private const val WORK_TAG = "scrobr_watch_mark"

        /**
         * Starts the unique retry job for a mark that could not be sent now.
         * The fixed-size payload is the job's input data (WatchMarkPlan.payload
         * keeps it under 8 KB, below WorkManager's 10 KB input cap), together
         * with the account identity. No credential is stored: the worker
         * reads the active credentials when it runs and compares the account.
         */
        fun enqueueUnsent(
            context: Context,
            tag: String,
            body: String,
            account: String?,
        ) {
            val id = UUID.randomUUID().toString()
            val data = Data.Builder()
                .putString(KEY_BODY, body.take(INPUT_LIMIT))
                .putString(KEY_ACCOUNT, account ?: "")
                .build()
            val request = request(tag, data)
            workManager(context).enqueueUniqueWork(id, ExistingWorkPolicy.KEEP, request)
        }
    }
}

/** One short "not marked" notice for a mark that could not be completed. */
object WatchMarkNotices {
    const val CHANNEL_ID = "scrobr_watch_mark_failures"
    const val NOTIFICATION_ID = 4999

    private fun createChannel(context: Context) {
        val channel = NotificationChannel(
            CHANNEL_ID,
            AppLanguage.text(
                context,
                "Not marked watched",
                "Non marqué comme vu",
            ),
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = AppLanguage.text(
                context,
                "A release notification could not mark an episode or movie as watched",
                "Une notification de sortie n’a pas pu marquer un épisode ou un film comme vu",
            )
            setShowBadge(false)
        }
        context.getSystemService(NotificationManager::class.java)
            ?.createNotificationChannel(channel)
    }

    fun notifyNotMarked(context: Context): Boolean {
        if (!CalendarNotifier.hasPermission(context)) return false
        createChannel(context)
        val title = AppLanguage.text(
            context,
            "Not marked watched",
            "Non marqué comme vu",
        )
        val text = AppLanguage.text(
            context,
            "Scrob did not accept the mark. Open the app to mark it there.",
            "Scrob n’a pas accepté le marquage. Ouvrez l’application pour le marquer.",
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_calendar)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_ERROR)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()
        return try {
            NotificationManagerCompat.from(context)
                .notify(NOTIFICATION_ID, notification)
            true
        } catch (_: SecurityException) {
            false
        }
    }
}
