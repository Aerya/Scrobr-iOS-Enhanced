package com.dw.scrobr

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReleaseNotificationTargetTest {
    private fun parse(
        vararg extras: Pair<String, Any?>,
    ): ReleaseNotificationTarget? {
        val map = extras.toMap()
        return ReleaseNotificationTarget.parse { name -> map[name] }
    }

    @Test
    fun movieExtrasProduceTheMoviePage() {
        val target = parse(
            "media_type" to "movie",
            "tmdb_id" to 603L,
            "show_tmdb_id" to null,
            "season_number" to null,
            "episode_number" to null,
        )
        assertEquals(603L, target?.tmdbId)
        assertTrue(target!!.isMovie)
        assertFalse(target.isShow)
        assertEquals(
            mapOf(
                "media_type" to "movie",
                "tmdb_id" to 603L,
                "show_tmdb_id" to null,
                "season_number" to null,
                "episode_number" to null,
            ),
            target.toMap(),
        )
    }

    @Test
    fun episodeExtrasProduceTheEpisodePage() {
        val target = parse(
            "media_type" to "episode",
            "tmdb_id" to "99",
            "show_tmdb_id" to 1399,
            "season_number" to 2,
            "episode_number" to "3",
        )
        assertEquals(1399L, target?.showTmdbId)
        assertEquals(2, target?.seasonNumber)
        assertEquals(3, target?.episodeNumber)
        assertTrue(target!!.isShow)
        assertEquals("episode", target.toMap()["media_type"])
    }

    @Test
    fun specialsAreEpisodeZero() {
        val target = parse(
            "media_type" to "episode",
            "tmdb_id" to 1L,
            "show_tmdb_id" to 2L,
            "season_number" to 0,
            "episode_number" to 0,
        )
        assertEquals(0, target?.seasonNumber)
        assertEquals(0, target?.episodeNumber)
    }

    @Test
    fun urlsRoutesAndNonNumericIdsAreIgnored() {
        assertNull(ReleaseNotificationTarget.parse { null })
        assertNull(
            parse(
                "media_type" to "movie",
                "tmdb_id" to "https://scrob.example/movie/603",
            ),
        )
        assertNull(parse("media_type" to "movie", "tmdb_id" to "/movie/603"))
        assertNull(parse("media_type" to "movie", "tmdb_id" to "603abc"))
        assertNull(parse("media_type" to "movie", "tmdb_id" to "https://evil.example/603"))
        // Beyond 2^53 - 1: Dart cannot hold it, so it is not an id.
        assertNull(parse("media_type" to "movie", "tmdb_id" to 1234567890123456789L))
        assertNull(parse("media_type" to "movie", "tmdb_id" to 9007199254740992L))
        assertNull(parse("media_type" to "movie", "tmdb_id" to 0L))
        assertNull(parse("media_type" to "movie", "tmdb_id" to -603L))
        assertNull(parse("media_type" to "show", "tmdb_id" to 603L))
        assertNull(parse("tmdb_id" to 603L))
        assertNull(parse("media_type" to "movie", "tmdb_id" to listOf(603)))
    }

    @Test
    fun episodesNeedShowSeasonAndEpisode() {
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 1399L,
                "season_number" to 1,
            ),
        )
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 1399L,
                "episode_number" to 1,
            ),
        )
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 0L,
                "season_number" to 1,
                "episode_number" to 1,
            ),
        )
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 1399L,
                "season_number" to -1,
                "episode_number" to 1,
            ),
        )
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 1399L,
                "season_number" to 1,
                "episode_number" to "x",
            ),
        )
        assertNull(
            parse(
                "media_type" to "episode",
                "tmdb_id" to 99L,
                "show_tmdb_id" to 1399L,
                "season_number" to 1,
                "episode_number" to 3L + Int.MAX_VALUE,
            ),
        )
    }
}
