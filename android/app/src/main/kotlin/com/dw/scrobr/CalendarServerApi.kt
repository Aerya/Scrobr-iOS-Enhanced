package com.dw.scrobr

import android.content.Context
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL

/** Minimal authenticated Scrob client used by the background worker. */
object CalendarServerApi {
    private const val GATE_KEY = "scrob-native-client"
    const val CACHE_KEY = "flutter.scrobr_notification_calendar_cache"
    private const val REFRESH_INTERVAL_MS = 6 * 60 * 60 * 1000L

    private data class Config(
        val base: String,
        val token: String?,
        val apiKey: String?,
        val server: String,
    )

    private fun config(context: Context): Config {
        val prefs = CalendarNotificationStore.prefs(context)
        val server = prefs.getString("flutter.scrobr_server", null)
            ?.trim()
            ?.trimEnd('/')
            ?.takeIf { it.isNotEmpty() }
            ?: throw IOException("Server is not configured")
        val token = (SecurePrefs.get(context, "active_token")
            ?: prefs.getString("flutter.scrob_token", null))
            ?.takeIf { it.isNotBlank() }
        val apiKey = (SecurePrefs.get(context, "active_api_key")
            ?: prefs.getString("flutter.scrob_api_key", null))
            ?.takeIf { it.isNotBlank() }
        if (token == null && apiKey == null) {
            throw IOException("Sign in again to refresh the calendar")
        }
        val base = if (server.endsWith("/api/proxy")) {
            server
        } else {
            "$server/api/proxy"
        }
        return Config(base = base, token = token, apiKey = apiKey, server = server)
    }

    /**
     * The account key of the credentials the next request would use, in the
     * same form as Dart's currentAccountKey ("server|user id", or
     * "server|key-<digest>" without a user id). Null when the server or the
     * credentials are missing, so a job that carries an account never falls
     * back to another account's credentials.
     */
    fun accountKey(context: Context): String? {
        val config = try {
            config(context)
        } catch (_: IOException) {
            return null
        }
        val prefs = CalendarNotificationStore.prefs(context)
        val me = prefs.getString(
            CalendarNotificationStore.CACHED_ME_KEY + config.server,
            null,
        )
        val userId = if (me.isNullOrBlank()) {
            null
        } else {
            runCatching { JSONObject(me).optLong("id").takeIf { it > 0L } }.getOrNull()
        }
        // The same inputs Dart's accountIdentity() uses, with the stored
        // server address verbatim (Dart stores it normalised): a user id
        // only for a token session, an API key always by its digest.
        return WatchMarkPlan.accountKey(
            storedServer = config.server,
            userId = userId,
            token = config.token,
            apiKey = config.apiKey,
        )
    }

    /** Status code of a failed [request]; null means a network-level failure. */
    fun httpStatus(error: Throwable): Int? =
        (error as? HttpStatusException)?.status

    class HttpStatusException(
        val status: Int,
        message: String,
    ) : IOException(message)

    /**
     * Reads the calendar. The server caches a computed payload for 24h, so a
     * forced refresh is only requested when that payload is older than the
     * six-hour poll interval (or has no timestamp at all).
     */
    fun fetchCalendar(context: Context): String {
        val prefs = CalendarNotificationStore.prefs(context)
        val started = System.currentTimeMillis()
        val first = try {
            request(context, "GET", "/calendar?days=14")
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "server",
                "GET calendar failed: ${short(error)}",
                "WARN",
            )
            // A 401 must reach the worker so the status UI can say
            // "sign in again"; serving a stale cache would hide the expiry.
            if (short(error).contains("401")) throw error
            val cached = prefs.getString(CACHE_KEY, null)
            if (!cached.isNullOrBlank()) {
                NotificationLog.add(context, "server", "using cached calendar")
                return cached
            }
            throw error
        }

        val computedAt = CalendarNotificationParser.parseComputedAt(first)
        val stale = computedAt == null ||
            System.currentTimeMillis() - computedAt >= REFRESH_INTERVAL_MS
        if (stale) {
            try {
                val refreshed = request(context, "POST", "/calendar/refresh?days=14")
                prefs.edit().putString(CACHE_KEY, refreshed).commit()
                NotificationLog.add(
                    context,
                    "server",
                    "calendar refreshed in ${System.currentTimeMillis() - started}ms",
                )
                return refreshed
            } catch (error: Exception) {
                NotificationLog.add(
                    context,
                    "server",
                    "forced refresh failed, using GET payload: ${short(error)}",
                    "WARN",
                )
            }
        }

        prefs.edit().putString(CACHE_KEY, first).commit()
        return first
    }

    fun request(
        context: Context,
        method: String,
        path: String,
        body: String? = null,
    ): String {
        val config = config(context)
        val started = System.currentTimeMillis()
        val connection = (URL("${config.base}$path").openConnection() as HttpURLConnection)
            .apply {
                requestMethod = method
                connectTimeout = 30_000
                readTimeout = 30_000
                useCaches = false
                instanceFollowRedirects = false
                setRequestProperty("Accept", "application/json")
                setRequestProperty("User-Agent", "Scrobr-Android")
                if (config.token != null) {
                    setRequestProperty("Authorization", "Bearer ${config.token}")
                }
                setRequestProperty("X-Api-Key", config.apiKey ?: GATE_KEY)
            }
        try {
            if (body != null) {
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            val host = runCatching { URI(config.base).host }.getOrNull() ?: "server"
            NotificationLog.add(
                context,
                "server",
                "$method $path via $host -> $code (${System.currentTimeMillis() - started}ms)",
            )
            if (code !in 200..299) {
                val detail = text.replace('\n', ' ').take(160)
                throw HttpStatusException(
                    code,
                    "HTTP $code${if (detail.isBlank()) "" else ": $detail"}",
                )
            }
            return text
        } finally {
            connection.disconnect()
        }
    }

    /** Resolves a TMDB show's TVDB id, which TVmaze uses for exact airtimes. */
    fun fetchShowTvdbId(context: Context, tmdbId: Long): Long? {
        val json = request(context, "GET", "/shows/$tmdbId")
        val root = JSONObject(json)
        return root.optLongField("tvdb_id")
            ?: root.optJSONObject("external_ids")?.optLongField("tvdb_id")
    }

    private fun short(error: Exception): String =
        (error.message ?: error.javaClass.simpleName).replace('\n', ' ').take(180)
}

private fun JSONObject.optLongField(key: String): Long? =
    if (!has(key) || isNull(key)) null else optLong(key)
