package com.dw.scrobr

/**
 * Where tapping a release notification should open. Built from the intent
 * extras, which arrive through an exported activity and are therefore
 * untrusted: only positive numeric ids are accepted, never a URL or a route.
 * The same rules as Dart's `parseReleaseNotification` in `lib/core/deep_links.dart`.
 */
data class ReleaseNotificationTarget(
    val isMovie: Boolean,
    val tmdbId: Long,
    val showTmdbId: Long? = null,
    val seasonNumber: Int? = null,
    val episodeNumber: Int? = null,
) {
    val isShow: Boolean get() = !isMovie

    fun toMap(): Map<String, Any?> = mapOf(
        "media_type" to if (isMovie) "movie" else "episode",
        "tmdb_id" to tmdbId,
        "show_tmdb_id" to showTmdbId,
        "season_number" to seasonNumber,
        "episode_number" to episodeNumber,
    )

    companion object {
        /**
         * `raw` looks up one intent extra. A negative, zero, over-long or
         * non-numeric value yields null, and so does an episode without its
         * show, season or episode number.
         */
        fun parse(raw: (String) -> Any?): ReleaseNotificationTarget? {
            val tmdbId = positiveLong(raw("tmdb_id")) ?: return null
            val type = (raw("media_type") as? String)?.trim()?.lowercase()
            if (type == "movie") {
                return ReleaseNotificationTarget(isMovie = true, tmdbId = tmdbId)
            }
            if (type != "episode") return null
            val show = positiveLong(raw("show_tmdb_id")) ?: return null
            val season = nonNegativeInt(raw("season_number")) ?: return null
            val episode = nonNegativeInt(raw("episode_number")) ?: return null
            return ReleaseNotificationTarget(
                isMovie = false,
                tmdbId = tmdbId,
                showTmdbId = show,
                seasonNumber = season,
                episodeNumber = episode,
            )
        }

        /** Largest id a JSON/Dart int holds exactly (2^53 - 1). */
        private const val MAX_ID = 9_007_199_254_740_991L

        private fun positiveLong(value: Any?): Long? {
            val id = when (value) {
                is Long -> value
                is Int -> value.toLong()
                is Short -> value.toLong()
                is Byte -> value.toLong()
                is String -> value.trim().takeIf { it.length in 1..16 }
                    ?.toLongOrNull()
                else -> null
            } ?: return null
            return id.takeIf { it in 1L..MAX_ID }
        }

        private fun nonNegativeInt(value: Any?): Int? {
            val number = when (value) {
                is Int -> value
                is Long -> value.takeIf { it in 0L..Int.MAX_VALUE.toLong() }
                    ?.toInt()
                is Short -> value.toInt()
                is Byte -> value.toInt()
                is String -> value.trim().takeIf { it.length in 1..9 }
                    ?.toIntOrNull()
                else -> null
            } ?: return null
            return number.takeIf { it >= 0 }
        }
    }
}
