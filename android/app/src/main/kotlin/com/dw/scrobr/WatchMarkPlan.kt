package com.dw.scrobr

import java.net.URI
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.util.Locale

/**
 * What "Mark watched" on a release notification sends, and how its outcome is
 * classified. Pure (JDK types only) so the rules are unit-tested without
 * Android.
 */
object WatchMarkPlan {
    /** The Scrob /history body: the same fields the notification action sent. */
    fun body(entry: CalendarNotificationEntry, tappedAt: Long): Map<String, Any> {
        val body = linkedMapOf<String, Any>(
            "media_type" to entry.mediaType,
            "completed" to true,
            // Scrob 2.45 (POST /history, WatchEventCreate.watched_at) accepts
            // watched_at; this keeps the tap time when the mark is sent late.
            "watched_at" to isoUtc(tappedAt),
        )
        if (entry.tmdbId != null) body["tmdb_id"] = entry.tmdbId
        if (entry.mediaType == "episode") {
            if (entry.showTmdbId != null) body["series_tmdb_id"] = entry.showTmdbId
            if (entry.seasonNumber != null) body["season_number"] = entry.seasonNumber
            if (entry.episodeNumber != null) body["episode_number"] = entry.episodeNumber
        }
        return body
    }

    /**
     * ISO-8601 UTC with milliseconds, e.g. 2027-01-01T09:30:00.000Z, always
     * with three fraction digits. Built by hand because the formatter drops
     * ".000" on older Android releases; the server accepts either form.
     */
    fun isoUtc(millis: Long): String {
        val utc = LocalDateTime.ofInstant(Instant.ofEpochMilli(millis), ZoneOffset.UTC)
        return String.format(
            Locale.US,
            "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
            utc.year,
            utc.monthValue,
            utc.dayOfMonth,
            utc.hour,
            utc.minute,
            utc.second,
            utc.nano / 1_000_000,
        )
    }

    /**
     * Whether the notification action has enough to mark [entry] watched over
     * the wire at all (a test entry or one without TMDB ids cannot be marked).
     */
    fun canSend(entry: CalendarNotificationEntry): Boolean {
        if (entry.tmdbId == null || entry.tmdbId <= 0L) return false
        if (entry.mediaType == "movie") return true
        if (entry.mediaType != "episode") return false
        val show = entry.showTmdbId
        val season = entry.seasonNumber
        val episode = entry.episodeNumber
        return show != null && show > 0L && season != null && season >= 0 &&
            episode != null && episode >= 0
    }

    /**
     * The JSON text to post. It also travels inside the retry job's input
     * Data, which WorkManager caps at 10 KB; the fixed-size body is well
     * under that, and an over-long entry is refused rather than truncated.
     */
    fun payload(entry: CalendarNotificationEntry, tappedAt: Long): String? {
        val text = json(body(entry, tappedAt))
        val size = text.toByteArray(StandardCharsets.UTF_8).size
        return if (size <= MAX_PAYLOAD_BYTES) text else null
    }

    /**
     * Flat JSON object from [fields], numbers and booleans bare and strings
     * quoted with `"` and `\` escaped like a JSON encoder. Built by hand
     * because org.json is an Android stub in JVM unit tests.
     */
    fun json(fields: Map<String, Any>): String =
        fields.entries.joinToString(",", "{", "}") { (name, value) ->
            val rendered = when (value) {
                is Number, is Boolean -> value.toString()
                else -> "\"" + value.toString()
                    .replace("\\", "\\\\")
                    .replace("\"", "\\\"") + "\""
            }
            "\"$name\":$rendered"
        }

    const val MAX_PAYLOAD_BYTES = 8000

    /** What to do after a mark-watched attempt, from its HTTP status and attempt number. */
    enum class Action { SENT, NOTICE, RETRY }

    /** Attempts include the immediate one the receiver makes when the user taps. */
    const val MAX_ATTEMPTS = 8

    private val PERMANENT_STATUSES = setOf(400, 401, 403, 422)
    private val ALREADY_RECORDED_STATUSES = setOf(409)

    /**
     * The decision for one attempt:
     * - 2xx: sent; done, never resent;
     * - 409: the server's duplicate check found the play already recorded
     *   (POST /history answers 409 duplicate_watch); that is a success, done;
     * - 400, 401, 403, 422: permanently refused; show the "not marked" notice;
     * - anything else with a status (404 — which Scrob also returns for
     *   TMDB/TVDB lookup failures — 408, 425, 429, 5xx, ...) and a
     *   network-level failure (no status: no network, timeout): retry until
     *   the attempt limit, then the notice and stop.
     * [attempt] is the 1-based attempt just made; [maxAttempts] is the total
     * allowed (the immediate attempt plus retries).
     */
    fun action(status: Int?, attempt: Int, maxAttempts: Int = MAX_ATTEMPTS): Action = when {
        status in 200..299 -> Action.SENT
        status in ALREADY_RECORDED_STATUSES -> Action.SENT
        status in PERMANENT_STATUSES -> Action.NOTICE
        attempt >= maxAttempts -> Action.NOTICE
        else -> Action.RETRY
    }

    /**
     * The same account key Dart uses (`accountIdentity` in
     * lib/core/accounts.dart). Dart already stores the normalised server
     * address, so the stored string is used verbatim (only trailing slashes
     * trimmed): "server|user id" only for a token session with a user id;
     * anything else — including every API-key session, for which the server
     * answers no profile — is "server|key-" plus the first 16 hex digits of
     * SHA-256(credential). The credential itself is never part of the key. A
     * missing server or nothing signed in yields null.
     */
    fun accountKey(
        storedServer: String?,
        userId: Long?,
        token: String?,
        apiKey: String?,
    ): String? {
        val origin = storedServer?.trim()?.trimEnd('/')?.takeIf { it.isNotEmpty() }
            ?: return null
        val hasToken = !token.isNullOrEmpty()
        val hasApiKey = !apiKey.isNullOrEmpty()
        if (!hasToken && !hasApiKey) return null
        if (hasToken && userId != null && userId > 0L) return "$origin|$userId"
        val secret = if (hasToken) token!! else apiKey!!
        return "$origin|key-" + sha256Hex(secret).take(16)
    }

    /**
     * Whether a pending mark stored for [jobAccount] may use the current
     * credentials ([currentAccount]): only for the same account on the same
     * server. Logged out or switched accounts means the mark is dropped;
     * a mark stored without an identity, or with nobody signed in, is never
     * sent (there is no account that can be shown to match).
     */
    fun accountMatches(jobAccount: String?, currentAccount: String?): Boolean {
        // No identity stored with the mark (nothing to compare against), or
        // nothing signed in now: never send it with whoever is active.
        if (jobAccount.isNullOrBlank() || currentAccount.isNullOrBlank()) {
            return false
        }
        return jobAccount == currentAccount
    }

    /**
     * Dart's AppState.normalizeOrigin, used ONLY to name backup files: trim,
     * default scheme https://, drop trailing slashes, drop a trailing
     * /api/proxy (and the slash that leaves), lowercase scheme and host, keep
     * port, path, query and fragment as written. Returns null for an empty
     * address or one without a host.
     */
    fun normalizeServer(value: String?): String? {
        var s = value?.trim() ?: return null
        if (s.isEmpty()) return null
        val lower = s.lowercase(Locale.US)
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
            s = "https://$s"
        }
        // Dart trims trailing slashes, drops one /api/proxy, then trims any
        // trailing slash that removal left behind.
        s = s.trimEnd('/')
        if (s.endsWith("/api/proxy")) s = s.removeSuffix("/api/proxy").trimEnd('/')
        val uri = try {
            URI(s)
        } catch (_: Exception) {
            return null
        }
        val scheme = uri.scheme?.lowercase(Locale.US)
        val host = uri.host?.lowercase(Locale.US)
        var rawPath = uri.rawPath ?: ""
        if (scheme == null || host == null) {
            // A part with an at-sign ("user@host") is user info.
            val joined = buildString {
                if (!uri.rawAuthority.isNullOrEmpty()) {
                    append(uri.rawAuthority.substringAfterLast('@'))
                }
                append(rawPath)
            }
            return if (joined.isEmpty()) "$scheme://" else "$scheme://$joined"
        }
        if (rawPath.endsWith("/api/proxy")) {
            rawPath = rawPath.removeSuffix("/api/proxy").trimEnd('/')
        }
        val port = if (uri.port >= 0) ":${uri.port}" else ""
        val query = uri.rawQuery?.let { "?$it" } ?: ""
        val fragment = uri.rawFragment?.let { "#$it" } ?: ""
        return "$scheme://$host$port$rawPath$query$fragment"
    }

    /** SHA-256 of the UTF-8 bytes of [value] as lowercase hex. */
    fun sha256Hex(value: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(value.toByteArray(StandardCharsets.UTF_8))
        val out = StringBuilder(digest.size * 2)
        for (byte in digest) {
            val v = byte.toInt() and 0xff
            out.append("0123456789abcdef"[v ushr 4])
            out.append("0123456789abcdef"[v and 0x0f])
        }
        return out.toString()
    }
}