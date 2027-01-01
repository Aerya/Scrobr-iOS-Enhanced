package com.dw.scrobr

import java.net.URI
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.Locale

/**
 * Names of the backup files the app writes into the user's backup folder, and
 * which of them may be pruned. Pure (JDK types only) so the rules are
 * unit-tested without Android or a document provider.
 *
 * A finished backup is "scrobr-backup-<server>-<hash>-<yyyyMMdd-HHmm>.bak".
 * <server> is a readable fragment of the server address (its lowercased host,
 * with an unusual port) and <hash> is the first 8 hex digits of SHA-256 over
 * the normalised address: lowercase scheme and host, port, path, query and
 * fragment kept, no user info, no trailing slash, no /api/proxy suffix. The
 * hash keeps two servers that share the readable fragment apart, so pruning
 * for one can never delete the other's files.
 *
 * Files named before this scheme existed ("scrobr-backup-<stamp>.bak"), files
 * of another server and anything else in the folder are never pruned, because
 * the server they belong to cannot be told from the name.
 */
object BackupFiles {
    private const val STEM = "scrobr-backup"
    const val TEMP_SUFFIX = ".part"
    const val EXTENSION = ".bak"
    private const val MAX_SERVER_TAG = 40
    private const val HASH_LENGTH = 8
    private val STAMP = Regex("[0-9]{8}-[0-9]{4}")
    private val UNSAFE = Regex("[^a-z0-9.]+")

    /**
     * The name part that identifies [serverUrl]'s server: a readable fragment
     * (lowercased host, plus "-p<port>" for a port other than 80/443) and the
     * hash of the normalised address. Null when no host can be read from it.
     */
    fun serverTag(serverUrl: String?): String? {
        val normalized = WatchMarkPlan.normalizeServer(serverUrl) ?: return null
        val uri = try {
            URI(normalized)
        } catch (_: Exception) {
            return null
        }
        val host = uri.host?.lowercase(Locale.US) ?: return null
        val readable = readableFragment(host, uri.port) ?: return null
        val hash = WatchMarkPlan.sha256Hex(normalized).take(HASH_LENGTH)
        return "$readable-$hash"
    }

    private fun readableFragment(host: String, port: Int): String? {
        val h = host.lowercase(Locale.US)
        val withPort = if (port > 0 && port != 443 && port != 80) {
            "${h}-p$port"
        } else {
            h
        }
        return withPort.replace(UNSAFE, "-")
            .trim('-')
            .take(MAX_SERVER_TAG)
            .trim('-')
            .ifEmpty { null }
    }

    /** Name of the finished backup for [serverTag] taken at [stamp]. */
    fun nameFor(tag: String, stamp: String): String =
        "$STEM-$tag-$stamp$EXTENSION"

    /** Temporary name while the same write is in progress. */
    fun tempNameFor(finalName: String): String = finalName + TEMP_SUFFIX

    /**
     * The server tag of one of this scheme's finished (or temporary) names:
     * <server>-<hash>-<stamp>[.part][.bak]. Null for anything else, so the
     * tag of a file whose server cannot be read is never guessed.
     */
    fun tagOf(name: String?): String? {
        val value = name ?: return null
        val temp = "$STEM-"
        if (!value.startsWith(temp)) return null
        var body = value.substring(temp.length)
        // A temporary name is the finished name plus ".part": read the tag
        // from the full name back at the top, where the stem is still there.
        if (body.endsWith(TEMP_SUFFIX)) {
            return tagOf("$STEM-" + body.removeSuffix(TEMP_SUFFIX))
        }
        if (body.endsWith(EXTENSION)) body = body.removeSuffix(EXTENSION)
        val match = TAIL.find(body) ?: return null
        // The tag is the fragment plus '-<hash>' (the regex starts at that '-').
        if (match.range.first <= 0) return null
        return body.substring(0, match.range.first) + "-" + match.groupValues[1]
    }

    /**
     * The stamp of one of this scheme's names for [serverTag], or null for
     * anything else: a legacy name, another server's file, another app's file,
     * a folder, a temporary or renamed copy.
     */
    fun stampOf(name: String?, serverTag: String): String? {
        val value = name ?: return null
        val prefix = "$STEM-$serverTag-"
        if (!value.startsWith(prefix) || !value.endsWith(EXTENSION)) return null
        val stamp = value.substring(prefix.length, value.length - EXTENSION.length)
        return stamp.takeIf { STAMP.matches(it) }
    }

    /** Whether [name] is one of the app's temporary write files. */
    fun isTemp(name: String?): Boolean {
        val value = name ?: return false
        if (value.contains('/') || value.contains('\\')) return false
        val temp = "$STEM-"
        if (!value.startsWith(temp) || !value.endsWith(TEMP_SUFFIX)) return false
        val middle = value.substring(temp.length, value.length - TEMP_SUFFIX.length)
        return middle.isNotEmpty()
    }

    /** Whether [name] has the shape this scheme gives a finished backup. */
    fun isSchemeName(name: String?): Boolean {
        val value = name ?: return false
        val temp = "$STEM-"
        if (!value.startsWith(temp) || !value.endsWith(EXTENSION)) return false
        val body = value.substring(temp.length, value.length - EXTENSION.length)
        // <server fragment>-<hash>-<stamp>: the stamp, the hash before it,
        // and a non-empty readable fragment before that. The fragment may
        // contain dots and hyphens, so match the tail instead of splitting.
        val match = TAIL.find(body) ?: return false
        return match.range.first > 0
    }

    private val TAIL = Regex("-([0-9a-f]{8})-([0-9]{8}-[0-9]{4})$")

    /**
     * Whether a stored length and a byte count agree. A reported length of 0
     * (or anything unknown, passed as -1) is not a mismatch: many cloud and
     * document providers only learn the size later, so the caller counts the
     * bytes itself. When even that fails, a stream that closed without error
     * is accepted.
     */
    fun lengthVerdict(reported: Long, expected: Long, counted: Long?): Boolean {
        if (reported > 0L) return reported == expected
        if (counted != null) return counted == expected
        return true
    }

    /**
     * Stale temporary files: this app's ".part" files written for the SAME
     * server tag whose backup stamp is more than [maxAgeMillis] before [now].
     * A ".part" file that is not one of this scheme (older versions' plain
     * "scrobr-backup-<stamp>.bak.part") or whose tag is another server's, or
     * whose stamp cannot be parsed, is never listed.
     */
    fun staleTemps(
        names: List<String?>,
        serverTag: String,
        now: Long,
        maxAgeMillis: Long = STALE_TEMP_MILLIS,
    ): List<String> {
        val out = mutableListOf<String>()
        for (name in names) {
            val value = name ?: continue
            if (!isTemp(value)) continue
            val finished = value.removeSuffix(TEMP_SUFFIX)
            if (tagOf(finished) != serverTag) continue
            val stamp = stampOf(finished, serverTag) ?: continue
            val writtenAt = parseStampMillis(stamp) ?: continue
            if (now - writtenAt > maxAgeMillis) out.add(value)
        }
        return out
    }

    const val STALE_TEMP_MILLIS = 24L * 60L * 60L * 1000L

    /** Local-time millis of a "yyyyMMdd-HHmm" stamp, or null when invalid. */
    fun parseStampMillis(stamp: String): Long? {
        val format = java.text.SimpleDateFormat("yyyyMMdd-HHmm", Locale.US)
        format.isLenient = false
        return try {
            format.parse(stamp)?.time
        } catch (_: java.text.ParseException) {
            null
        }
    }

    /**
     * Names to delete after a new backup was written: only finished backups
     * of the same server ([serverTag]) beyond [keep] newest, judged by their
     * stamp. Anything whose server cannot be told (legacy or other-server
     * name, another tag) is left alone, as is a temporary file.
     */
    fun toPrune(names: List<String?>, serverTag: String, keep: Int): List<String> {
        val limit = keep.coerceIn(1, 100)
        val mine = names.filterNotNull()
            .mapNotNull { name ->
                val stamp = stampOf(name, serverTag) ?: return@mapNotNull null
                name to stamp
            }
            .sortedByDescending { it.second }
        return mine.drop(limit).map { it.first }
    }
}
