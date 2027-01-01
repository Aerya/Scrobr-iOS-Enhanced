package com.dw.scrobr

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class BackupWorker(
    context: Context,
    params: WorkerParameters,
) : Worker(context, params) {
    override fun doWork(): Result {
        val context = applicationContext
        return try {
            val backupUri = prefs(context).getString("flutter.scrobr_backup_uri", null)
                ?: throw IllegalStateException("No backup folder selected")
            // Named when the run starts, so two runs in the same minute
            // are kept apart by the job's unique identity.
            val stamp = SimpleDateFormat("yyyyMMdd-HHmm", Locale.US)
                .format(Date(System.currentTimeMillis()))
            val download = download(context)
            val file = write(context, backupUri, download, stamp)
            // Prune only after a complete backup landed, and never let a
            // pruning problem fail the backup that already succeeded.
            try {
                prune(context, backupUri, download.serverTag)
            } catch (error: Exception) {
                NotificationLog.add(
                    context,
                    "backup",
                    "prune skipped: ${error.message ?: error.javaClass.simpleName}",
                    "WARN",
                )
            }
            prefs(context).edit()
                .putString(
                    "flutter.scrobr_backup_last",
                    file.name ?: download.finalName,
                )
                .remove("flutter.scrobr_backup_last_error")
                .commit()
            Result.success()
        } catch (e: Exception) {
            prefs(context).edit()
                .putString(
                    "flutter.scrobr_backup_last_error",
                    (e.message ?: e.javaClass.simpleName).take(300),
                )
                .commit()
            Result.failure()
        } finally {
            BackupScheduler.scheduleNext(context, append = true)
        }
    }

    private data class Download(
        val bytes: ByteArray,
        val serverTag: String?,
        val finalName: String,
    )

    private fun download(context: Context): Download {
        val prefs = prefs(context)
        val server = prefs.getString("flutter.scrobr_server", null)
            ?.trim()?.trimEnd('/')
            ?: throw IllegalStateException("Server is not configured")
        val token = SecurePrefs.get(context, "active_token")
            ?: prefs.getString("flutter.scrob_token", null)
            ?: throw IllegalStateException("Sign in again to renew backups")
        val origin = if (server.endsWith("/api/proxy")) {
            server.removeSuffix("/api/proxy")
        } else {
            server
        }
        val url = URL("$origin/api/proxy/admin/backup")
        val connection = (url.openConnection() as HttpURLConnection)
            .apply {
                requestMethod = "GET"
                connectTimeout = 30_000
                readTimeout = 120_000
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("X-Api-Key", "scrob-native-client")
                setRequestProperty("Accept", "application/octet-stream")
            }
        try {
            val code = connection.responseCode
            if (code !in 200..299) {
                throw IOException("Backup request failed (HTTP $code)")
            }
            val bytes = connection.inputStream.use { it.readBytes() }
            if (bytes.isEmpty()) {
                throw IOException("The server sent an empty backup")
            }
            return Download(bytes, BackupFiles.serverTag(origin), "")
        } finally {
            connection.disconnect()
        }
    }

    /**
     * Writes the backup under a temporary name in the chosen folder, checks
     * that the stream closed cleanly and that the folder's copy is complete
     * (by its reported length, or by counting the bytes when the provider
     * does not report a size), and only then renames it to the final name.
     * A failure part-way deletes only that temporary file, never a file that
     * has become the final backup.
     */
    private fun write(
        context: Context,
        treeUri: String,
        rawDownload: Download,
        stamp: String,
    ): DocumentFile {
        val root = DocumentFile.fromTreeUri(context, Uri.parse(treeUri))
            ?: throw IllegalStateException("Backup folder is unavailable")
        // Without a server tag the name must not claim a server: a generic
        // "default" tag can never be a real one, so the file is written but
        // never pruned later.
        val finalName = BackupFiles.nameFor(rawDownload.serverTag ?: "default", stamp)
        val download = rawDownload.copy(finalName = finalName)
        val tempName = BackupFiles.tempNameFor(finalName)
        // A killed run leaves its ".part" behind; clear this server's old ones.
        removeStaleTemps(context, root, rawDownload.serverTag)
        val temp = root.createFile(MIME_STREAM, tempName)
            ?: throw IllegalStateException("Could not create backup file")
        try {
            val output = context.contentResolver.openOutputStream(temp.uri, "w")
                ?: throw IllegalStateException("Could not open backup file")
            output.use { it.write(download.bytes) }
            if (!isComplete(context, temp, temp.uri, download.bytes.size.toLong())) {
                throw IOException(
                    "Backup file is incomplete: wrote ${download.bytes.size} bytes, " +
                        "the folder reports ${temp.length()}",
                )
            }
            val landed = finish(context, root, temp, finalName, download.bytes)
            NotificationLog.add(
                context,
                "backup",
                "saved ${landed.name ?: finalName} bytes=${download.bytes.size}",
            )
            return landed
        } catch (error: Exception) {
            deleteQuietly(context, temp)
            throw error
        }
    }

    /**
     * Checks a document just written: the stream already closed without
     * error. A positive reported length must equal [expected]; a reported 0
     * or -1 (unknown) is counted by reopening the document, and when that
     * fails the cleanly closed stream is trusted. A count that differs fails.
     */
    private fun isComplete(
        context: Context,
        file: DocumentFile,
        uri: Uri,
        expected: Long,
    ): Boolean {
        val reported = file.length().takeIf { it >= 0L } ?: -1L
        if (reported > 0L) return BackupFiles.lengthVerdict(reported, expected, null)
        val counted = countBytes(context, uri)
        return BackupFiles.lengthVerdict(reported, expected, counted)
    }

    private fun countBytes(context: Context, uri: Uri): Long? = try {
        context.contentResolver.openInputStream(uri)?.use { input ->
            val buffer = ByteArray(16 * 1024)
            var total = 0L
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                total += read
            }
            total
        }
    } catch (_: Exception) {
        null
    }

    /**
     * Renames [temp] to [finalName] with the full name (including ".bak":
     * providers that use the requested name as-is would otherwise lose the
     * extension). When the provider keeps the document's uri (opaque ids) or
     * changes it, the renamed document is the finished backup and nothing is
     * deleted. If the provider cannot rename, the backup is copied into a new
     * file under the final name and the temporary file is deleted only after
     * that copy is complete; a failed copy is deleted and reported.
     */
    private fun finish(
        context: Context,
        root: DocumentFile,
        temp: DocumentFile,
        finalName: String,
        bytes: ByteArray,
    ): DocumentFile {
        val renamed = try {
            DocumentsContract.renameDocument(
                context.contentResolver,
                temp.uri,
                finalName,
            )
        } catch (_: Exception) {
            null
        }
        val renamedFile = renamed?.let { uri -> DocumentFile.fromSingleUri(context, uri) }
        if (renamedFile != null && renamedFile.exists()) {
            // renamedFile.uri == temp.uri means the rename succeeded in place
            // (opaque document ids): the verified content already has the
            // final name. Never delete it here.
            val actual = renamedFile.name
            if (actual != null && actual != finalName) {
                NotificationLog.add(
                    context,
                    "backup",
                    "provider named the backup $actual instead of $finalName",
                    "WARN",
                )
            }
            return renamedFile
        }
        val copy = root.createFile(MIME_STREAM, finalName)
            ?: throw IOException("The backup folder cannot rename or create files")
        try {
            val output = context.contentResolver.openOutputStream(copy.uri, "w")
                ?: throw IOException("Could not open the renamed backup file")
            output.use { it.write(bytes) }
            val reported = copy.length().takeIf { it >= 0L } ?: -1L
            val complete = if (reported > 0L) {
                reported == bytes.size.toLong()
            } else {
                val counted = countBytes(context, copy.uri)
                if (counted == null) true else counted == bytes.size.toLong()
            }
            if (!complete) {
                throw IOException(
                    "The copied backup is incomplete: ${bytes.size} bytes, " +
                        "the folder reports $reported",
                )
            }
        } catch (error: Exception) {
            deleteQuietly(context, copy)
            throw error
        }
        deleteQuietly(context, temp)
        NotificationLog.add(
            context,
            "backup",
            "provider did not rename; copied to ${copy.name ?: finalName} and " +
                "removed the temporary file",
            "WARN",
        )
        return copy
    }

    /** Deletes old ".part" files of this same server; never anything else. */
    private fun removeStaleTemps(context: Context, root: DocumentFile, serverTag: String?) {
        if (serverTag == null) return
        try {
            val files = root.listFiles()
            val now = System.currentTimeMillis()
            val names = files.filter { it.isFile }.map { it.name }
            val doomed = BackupFiles.staleTemps(names, serverTag, now)
                .toSet()
            for (file in files) {
                if (!file.isFile || file.name !in doomed) continue
                if (runCatching { file.delete() }.getOrDefault(false)) {
                    NotificationLog.add(
                        context,
                        "backup",
                        "removed stale temporary ${file.name}",
                    )
                }
            }
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "backup",
                "stale temporary cleanup skipped: ${error.javaClass.simpleName}",
                "WARN",
            )
        }
    }

    private fun deleteQuietly(context: Context, file: DocumentFile?) {
        if (file == null) return
        try {
            file.delete()
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "backup",
                "could not delete ${file.name ?: "temporary file"}: ${error.javaClass.simpleName}",
                "WARN",
            )
        }
    }

    private fun prune(context: Context, treeUri: String, serverTag: String?) {
        if (serverTag == null) {
            NotificationLog.add(context, "backup", "prune skipped: server unknown", "WARN")
            return
        }
        val root = DocumentFile.fromTreeUri(context, Uri.parse(treeUri)) ?: return
        val keep = prefs(context)
            .getLong("flutter.scrobr_backup_keep", 7L)
            .toInt()
            .coerceIn(1, 100)
        val files = root.listFiles()
        // Only finished backups: a ".part" file is never pruned here.
        val finished = files.filter {
            it.isFile && it.name?.endsWith(BackupFiles.EXTENSION) == true
        }
        val doomed = BackupFiles.toPrune(
            finished.map { it.name },
            serverTag,
            keep,
        ).toSet()
        var removed = 0
        for (file in finished) {
            if (file.name !in doomed) continue
            if (runCatching { file.delete() }.getOrDefault(false)) removed++
        }
        NotificationLog.add(
            context,
            "backup",
            "pruned $removed old backups for $serverTag (keep=$keep)",
        )
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    companion object {
        private const val MIME_STREAM = "application/octet-stream"
    }
}
