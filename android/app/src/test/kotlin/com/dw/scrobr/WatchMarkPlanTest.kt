package com.dw.scrobr

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchMarkPlanTest {
    private val episode = CalendarNotificationEntry(
        key = "show:1399:2027-01-01",
        mediaType = "episode",
        title = "Winterfell",
        subtitle = "S1E1",
        releaseDate = "2027-01-01",
        tmdbId = 99L,
        showTmdbId = 1399L,
        seasonNumber = 1,
        episodeNumber = 2,
        origin = CalendarNotificationStore.ORIGIN_SERVER,
    )

    private val movie = CalendarNotificationEntry(
        key = "movie:603:2027-01-01",
        mediaType = "movie",
        title = "The Matrix",
        subtitle = "Movie release",
        releaseDate = "2027-01-01",
        tmdbId = 603L,
        origin = CalendarNotificationStore.ORIGIN_SERVER,
    )

    @Test
    fun episodeBodyCarriesTheTapTimeAsWatchedAt() {
        val tapped = 1_800_000_000_000L
        val body = WatchMarkPlan.body(episode, tapped)
        assertEquals("episode", body["media_type"])
        assertEquals(99L, body["tmdb_id"])
        assertEquals(1399L, body["series_tmdb_id"])
        assertEquals(1, body["season_number"])
        assertEquals(2, body["episode_number"])
        assertEquals(true, body["completed"])
        // 1_800_000_000 s since the epoch is 2027-01-15 08:00:00 UTC.
        assertEquals("2027-01-15T08:00:00.000Z", body["watched_at"])
        assertEquals(WatchMarkPlan.isoUtc(tapped), body["watched_at"])
        assertFalse(body.containsKey("series_tvdb_id"))
        assertEquals("2027-01-15T08:00:00.123Z", WatchMarkPlan.isoUtc(tapped + 123L))
    }

    @Test
    fun movieBodyHasNoEpisodeFields() {
        val body = WatchMarkPlan.body(movie, 0L)
        assertEquals("movie", body["media_type"])
        assertEquals(603L, body["tmdb_id"])
        assertEquals(true, body["completed"])
        assertEquals("1970-01-01T00:00:00.000Z", body["watched_at"])
        assertFalse(body.containsKey("series_tmdb_id"))
        assertFalse(body.containsKey("season_number"))
        assertFalse(body.containsKey("episode_number"))
    }

    @Test
    fun payloadIsTheJsonBodyUnderTheWorkManagerLimit() {
        val payload = WatchMarkPlan.payload(episode, 1_800_000_000_000L)
        assertEquals(
            "{\"media_type\":\"episode\",\"completed\":true," +
                "\"watched_at\":\"2027-01-15T08:00:00.000Z\",\"tmdb_id\":99," +
                "\"series_tmdb_id\":1399,\"season_number\":1,\"episode_number\":2}",
            payload,
        )
        val size = payload!!.toByteArray(Charsets.UTF_8).size
        assertTrue(size <= WatchMarkPlan.MAX_PAYLOAD_BYTES)
        assertTrue(WatchMarkPlan.MAX_PAYLOAD_BYTES < WatchMarkWorker.INPUT_LIMIT)
        assertTrue(WatchMarkWorker.INPUT_LIMIT < 10_000)
        // The payload is built from the ids only (key, title, subtitle and
        // date are never sent), so an over-long title cannot push it over.
        val trimmed = episode.copy(key = "k".repeat(20_000), title = "t".repeat(20_000))
        assertEquals(payload, WatchMarkPlan.payload(trimmed, 1_800_000_000_000L))
        // The other fields are bounded by the entry store; a timestamp years
        // ahead (one more digit) still fits.
        val farFuture = WatchMarkPlan.payload(episode, 253_402_300_799_000L)
        assertNotNull(farFuture)
        assertTrue(
            farFuture!!.toByteArray(Charsets.UTF_8).size <= WatchMarkPlan.MAX_PAYLOAD_BYTES,
        )
    }

    @Test
    fun jsonQuotesAndEscapesStrings() {
        val text = WatchMarkPlan.json(
            linkedMapOf("a" to "x\"y\\z", "n" to 5, "b" to true),
        )
        assertEquals("{\"a\":\"x\\\"y\\\\z\",\"n\":5,\"b\":true}", text)
    }

    @Test
    fun onlyEntriesWithMediaIdsCanBeSent() {
        assertTrue(WatchMarkPlan.canSend(episode))
        assertTrue(WatchMarkPlan.canSend(movie))
        // Specials are season 0, episode 0.
        assertTrue(
            WatchMarkPlan.canSend(episode.copy(seasonNumber = 0, episodeNumber = 0)),
        )
        assertFalse(WatchMarkPlan.canSend(episode.copy(tmdbId = null)))
        assertFalse(WatchMarkPlan.canSend(episode.copy(showTmdbId = null)))
        assertFalse(WatchMarkPlan.canSend(episode.copy(seasonNumber = null)))
        assertFalse(WatchMarkPlan.canSend(episode.copy(episodeNumber = null)))
        assertFalse(WatchMarkPlan.canSend(episode.copy(showTmdbId = 0L)))
        assertFalse(WatchMarkPlan.canSend(movie.copy(tmdbId = null)))
        assertFalse(
            WatchMarkPlan.canSend(
                CalendarNotificationEntry(
                    key = "test:abc",
                    mediaType = "episode",
                    title = "Test release",
                    subtitle = "",
                    releaseDate = "2027-01-01",
                    origin = CalendarNotificationStore.ORIGIN_TEST,
                ),
            ),
        )
    }

    @Test
    fun theOutcomeOfAnAttemptFollowsTheServerAnswer() {
        fun act(
            status: Int?,
            attempt: Int = 1,
            maxAttempts: Int = WatchMarkPlan.MAX_ATTEMPTS,
        ) = WatchMarkPlan.action(status, attempt, maxAttempts)
        // 2xx: recorded.
        assertEquals(WatchMarkPlan.Action.SENT, act(200))
        assertEquals(WatchMarkPlan.Action.SENT, act(201))
        assertEquals(WatchMarkPlan.Action.SENT, act(204))
        // 409 duplicate_watch: the play is already recorded, so done.
        assertEquals(WatchMarkPlan.Action.SENT, act(409))
        assertEquals(WatchMarkPlan.Action.SENT, act(409, attempt = WatchMarkPlan.MAX_ATTEMPTS))
        // Permanently refused.
        assertEquals(WatchMarkPlan.Action.NOTICE, act(400))
        assertEquals(WatchMarkPlan.Action.NOTICE, act(401))
        assertEquals(WatchMarkPlan.Action.NOTICE, act(403))
        assertEquals(WatchMarkPlan.Action.NOTICE, act(422))
        // 404 is retried: Scrob also answers 404 for TMDB/TVDB lookup errors.
        assertEquals(WatchMarkPlan.Action.RETRY, act(404))
        assertEquals(WatchMarkPlan.Action.RETRY, act(404, attempt = WatchMarkPlan.MAX_ATTEMPTS - 1))
        // Other retryable statuses and network-level failures (no status).
        assertEquals(WatchMarkPlan.Action.RETRY, act(null))
        assertEquals(WatchMarkPlan.Action.RETRY, act(0))
        assertEquals(WatchMarkPlan.Action.RETRY, act(408))
        assertEquals(WatchMarkPlan.Action.RETRY, act(425))
        assertEquals(WatchMarkPlan.Action.RETRY, act(429))
        assertEquals(WatchMarkPlan.Action.RETRY, act(500))
        assertEquals(WatchMarkPlan.Action.RETRY, act(502))
        assertEquals(WatchMarkPlan.Action.RETRY, act(503))
        // At the last attempt a retryable failure stops with the notice.
        assertEquals(WatchMarkPlan.Action.NOTICE, act(null, attempt = WatchMarkPlan.MAX_ATTEMPTS))
        assertEquals(WatchMarkPlan.Action.NOTICE, act(503, attempt = WatchMarkPlan.MAX_ATTEMPTS))
        assertEquals(
            WatchMarkPlan.Action.NOTICE,
            act(503, attempt = WatchMarkPlan.MAX_ATTEMPTS + 1),
        )
        // Custom limits.
        assertEquals(WatchMarkPlan.Action.RETRY, act(503, attempt = 2, maxAttempts = 3))
        assertEquals(WatchMarkPlan.Action.NOTICE, act(503, attempt = 3, maxAttempts = 3))
        assertEquals(WatchMarkPlan.Action.SENT, act(200, attempt = 3, maxAttempts = 3))
    }

    @Test
    fun sha256MatchesTheStandardVectors() {
        assertEquals(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            WatchMarkPlan.sha256Hex(""),
        )
        assertEquals(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            WatchMarkPlan.sha256Hex("abc"),
        )
        // 55 and 64 byte inputs: the padding boundary.
        assertEquals(
            "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
            WatchMarkPlan.sha256Hex("a".repeat(55)),
        )
        assertEquals(
            "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb",
            WatchMarkPlan.sha256Hex("a".repeat(64)),
        )
    }

    @Test
    fun accountKeyMatchesTheDartAccountIdentity() {
        val server = "https://scrob.example"
        val token = "secret-token-value"
        // Vectors computed with Dart's accountIdentity() for the same inputs.
        assertEquals(
            "$server|42",
            WatchMarkPlan.accountKey(storedServer = server, 42L, token, null),
        )
        assertEquals(
            "$server|key-e578add6b8420b29",
            WatchMarkPlan.accountKey(storedServer = server, null, token, null),
        )
        assertEquals(
            "$server|key-e578add6b8420b29",
            WatchMarkPlan.accountKey(storedServer = server, null, null, token),
        )
        // An API-key session never uses a user id, even when one is known.
        assertEquals(
            "$server|key-e578add6b8420b29",
            WatchMarkPlan.accountKey(storedServer = server, 42L, null, token),
        )
        // A token session with a user id is identified by the id, even when
        // an API key is also present (the same as Dart's accountIdentity).
        assertEquals(
            "$server|42",
            WatchMarkPlan.accountKey(storedServer = server, 42L, token, "api-key-value"),
        )
        // Without a user id the token's digest is used, not the API key's.
        assertEquals(
            "$server|key-e578add6b8420b29",
            WatchMarkPlan.accountKey(storedServer = server, null, token, "api-key-value"),
        )
        assertEquals(
            "$server|key-d9298a10d1b07358",
            WatchMarkPlan.accountKey(storedServer = server, null, "other", null),
        )
        // 16 hex digits after the prefix; the credential is never in the key.
        val keyed = WatchMarkPlan.accountKey(storedServer = server, null, token, null)!!
        assertEquals(16, keyed.substringAfter("|key-").length)
        assertFalse(keyed.contains(token))
        assertNull(WatchMarkPlan.accountKey(storedServer = server, 42L, null, null))
        assertNull(WatchMarkPlan.accountKey(storedServer = null, 42L, token, null))
        assertNull(WatchMarkPlan.accountKey(storedServer = " ", 42L, token, null))
        assertNull(WatchMarkPlan.accountKey(storedServer = server, 42L, "", ""))
    }

    @Test
    fun accountKeyUsesTheStoredServerVerbatim() {
        // Dart stores the normalised server, so whatever is stored (minus a
        // trailing slash) is the key's server part: no URL normalisation here.
        val token = "secret-token-value"
        assertEquals(
            "https://scrob.example:443|42",
            WatchMarkPlan.accountKey(
            storedServer = "https://scrob.example:443", 42L, token, null,
        ),
        )
        assertEquals(
            "https://scrob.example/Path|key-e578add6b8420b29",
            WatchMarkPlan.accountKey(
            storedServer = "https://scrob.example/Path/", null, token, null,
        ),
        )
        assertEquals(
            "https://scrob.example|42",
            WatchMarkPlan.accountKey(
            storedServer = " https://scrob.example// ", 42L, token, null,
        ),
        )
        assertNull(WatchMarkPlan.accountKey(
            storedServer = "/", 42L, token, null,
        ))
    }

    @Test
    fun normalizeServerMatchesDart() {
        // Used only for backup file tags (vectors from test/core_utils_test.dart).
                assertEquals(
            "https://scrob.example.com",
            WatchMarkPlan.normalizeServer("scrob.example.com"),
        )
        assertEquals(
            "https://scrob.example.com",
            WatchMarkPlan.normalizeServer("https://scrob.example.com/api/proxy/"),
        )
        assertEquals("http://example.com", WatchMarkPlan.normalizeServer("HTTP://Example.com"))
        assertEquals(
            "https://scrob.example.com/Path/Case",
            WatchMarkPlan.normalizeServer("HTTPS://Scrob.Example.COM/Path/Case/"),
        )
        assertEquals(
            "https://scrob.example.com:8443",
            WatchMarkPlan.normalizeServer("https://Scrob.Example.com:8443"),
        )
        assertEquals(
            "http://[fd00::1]:8000",
            WatchMarkPlan.normalizeServer("  http://[FD00::1]:8000  "),
        )
                assertEquals(
            "https://scrob.example",
            WatchMarkPlan.normalizeServer("https://scrob.example/"),
        )
        // Trailing slashes go first, then one /api/proxy suffix is dropped,
        // then the slash that leaves is dropped too: this is the origin.
        assertEquals(
            "https://scrob.example",
            WatchMarkPlan.normalizeServer("https://scrob.example/api/proxy/api/proxy/"),
        )
        // The path is case-sensitive: /Api/Proxy is not the proxy suffix, and
        // only a suffix at the very end is dropped.
        assertEquals(
            "https://scrob.example/api/proxy/Api/Proxy",
            WatchMarkPlan.normalizeServer("https://scrob.example/api/proxy/Api/Proxy"),
        )
        assertNull(WatchMarkPlan.normalizeServer(""))
        assertNull(WatchMarkPlan.normalizeServer("   "))
        assertNull(WatchMarkPlan.normalizeServer(null))
    }

    @Test
    fun aJobOnlyRunsForTheAccountThatTappedIt() {
        val key = "https://scrob.example|42"
        assertTrue(WatchMarkPlan.accountMatches(key, key))
        assertFalse(WatchMarkPlan.accountMatches(key, "https://scrob.example|7"))
        assertFalse(WatchMarkPlan.accountMatches(key, null))
        assertFalse(WatchMarkPlan.accountMatches(key, "https://other.example|42"))
        assertFalse(WatchMarkPlan.accountMatches(null, key))
        assertFalse(WatchMarkPlan.accountMatches("", ""))
        // Unknown when the tap happened, or signed out now: never sent.
        assertFalse(WatchMarkPlan.accountMatches("", key))
        assertFalse(WatchMarkPlan.accountMatches("", null))
    }
}
