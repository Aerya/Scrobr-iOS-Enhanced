package com.dw.scrobr

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SnoozePlanTest {
    private val release = CalendarNotificationEntry(
        key = "show:1399:2027-01-01",
        mediaType = "episode",
        title = "Winterfell",
        subtitle = "S1E1",
        releaseDate = "2027-01-01",
        exactAt = 1_800_000_000_000L,
        exactSource = "tvmaze",
        tmdbId = 99L,
        showTmdbId = 1399L,
        seasonNumber = 1,
        episodeNumber = 1,
        origin = CalendarNotificationStore.ORIGIN_SERVER,
        updatedAt = 1_800_000_000_000L,
        firedAt = 1_800_000_100_000L,
    )

    private fun storedAfterDelivery(
        armed: CalendarNotificationEntry,
        now: Long,
    ) = SnoozePlan.deliveredStored(armed, now)

    @Test
    fun snoozingKeepsTheOriginalReleaseAndMovesOnlyTheAlarm() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        assertEquals(release.key, armed.key)
        assertEquals(release.origin, armed.origin)
        assertFalse(armed.origin == CalendarNotificationStore.ORIGIN_TEST)
        assertEquals(release.title, armed.title)
        assertEquals(release.subtitle, armed.subtitle)
        assertEquals(release.tmdbId, armed.tmdbId)
        assertEquals(release.showTmdbId, armed.showTmdbId)
        assertEquals(release.seasonNumber, armed.seasonNumber)
        assertEquals(release.episodeNumber, armed.episodeNumber)
        assertEquals(release.mediaType, armed.mediaType)
        assertEquals(release.releaseDate, armed.releaseDate)
        assertEquals(now + 3600L * 1000L, armed.exactAt)
        assertEquals(SnoozePlan.SOURCE, armed.exactSource)
        assertTrue(SnoozePlan.isSnoozed(armed))
        assertNotNull(armed.firedAt)
        assertEquals(now, armed.updatedAt)
    }

    @Test
    fun aSnoozedAlarmDeliversAsItselfThenStoresAsNever() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        val fireAt = armed.exactAt!!
        // What the receiver posts when the snoozed alarm fires: the same
        // release, unfired, so the notification is not a "Test" notice.
        val due = SnoozePlan.delivered(armed)
        assertNull(due.firedAt)
        assertEquals(CalendarNotificationStore.ORIGIN_SERVER, due.origin)
        assertEquals("Winterfell", due.title)
        assertEquals("S1E1", due.subtitle)
        assertEquals(1399L, due.showTmdbId)
        assertEquals(1, due.seasonNumber)
        assertEquals(1, due.episodeNumber)
        assertEquals(fireAt, due.exactAt)
        // What the receiver stores after posting: fired, snooze state gone.
        val stored = storedAfterDelivery(armed, fireAt + 10L)
        assertEquals(fireAt + 10L, stored.firedAt)
        assertNull(stored.exactSource)
        assertFalse(SnoozePlan.isSnoozed(stored))
        assertFalse(SnoozePlan.keepsEntry(stored))
        // The row must never be scheduled again: whatever the moment.
        assertEquals(SnoozePlan.Schedulable.Never, SnoozePlan.schedulable(stored, fireAt + 11L))
        assertEquals(
            SnoozePlan.Schedulable.Never,
            SnoozePlan.schedulable(stored, fireAt + 86_400_000L),
        )
        assertEquals(
            SnoozePlan.Schedulable.Never,
            SnoozePlan.schedulable(stored, fireAt - 1_000L),
        )
        // And a second snooze of the re-posted notification, then delivery,
        // behaves exactly the same again.
        val secondNow = fireAt + 5_000L
        val second = SnoozePlan.arm(due, delaySeconds = 3600, now = secondNow)
        assertEquals(secondNow + 3600L * 1000L, second.exactAt)
        assertEquals(
            SnoozePlan.Schedulable.At(secondNow + 3600L * 1000L),
            SnoozePlan.schedulable(second, secondNow),
        )
        val secondStored = storedAfterDelivery(second, second.exactAt!! + 10L)
        assertNull(secondStored.exactSource)
        assertEquals(
            SnoozePlan.Schedulable.Never,
            SnoozePlan.schedulable(secondStored, second.exactAt!! + 11L),
        )
        assertEquals(release.title, secondStored.title)
        assertEquals(release.showTmdbId, secondStored.showTmdbId)
        assertEquals(release.seasonNumber, secondStored.seasonNumber)
        assertEquals(release.episodeNumber, secondStored.episodeNumber)
        assertEquals(release.origin, secondStored.origin)
    }

    @Test
    fun anOrdinaryReleaseKeepsItsOriginalPlanIncludingPastAndHorizon() {
        val now = 1_800_000_500_000L
        val unfired = release.copy(firedAt = null)
        // Unfired entries are always left to firePlanOrNull, whatever their
        // exact time: the scheduler must not shortcut them to At/Never.
        assertEquals(SnoozePlan.Schedulable.ByPlan, SnoozePlan.schedulable(unfired, now))
        // Exact time in the past: still ByPlan, so firePlanOrNull can apply
        // its date/fallback and catch-up rules as before.
        val past = unfired.copy(exactAt = now - 60_000L)
        assertEquals(SnoozePlan.Schedulable.ByPlan, SnoozePlan.schedulable(past, now))
        // Far in the future (beyond the 15-day horizon): ByPlan, so
        // firePlanOrNull drops it as before instead of scheduling it.
        val far = unfired.copy(exactAt = now + 30L * 24 * 60 * 60 * 1000L)
        assertEquals(SnoozePlan.Schedulable.ByPlan, SnoozePlan.schedulable(far, now))
        // A released, fired entry gets nothing.
        assertEquals(SnoozePlan.Schedulable.Never, SnoozePlan.schedulable(release, now))
        // The same holds with no exact time at all (date-only releases).
        assertEquals(
            SnoozePlan.Schedulable.ByPlan,
            SnoozePlan.schedulable(unfired.copy(exactAt = null, exactSource = null), now),
        )
    }

    @Test
    fun aPendingSnoozeIsScheduledAgainWhateverItsReleaseDate() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        val fireAt = armed.exactAt!!
        // rescheduleAll after an app start, sync, 6-hour worker or reboot.
        assertEquals(SnoozePlan.Schedulable.At(fireAt), SnoozePlan.schedulable(armed, now))
        assertEquals(SnoozePlan.Schedulable.At(fireAt), SnoozePlan.schedulable(armed, fireAt - 1L))
        // The release date does not matter: an old date is still scheduled.
        assertEquals(
            SnoozePlan.Schedulable.At(fireAt),
            SnoozePlan.schedulable(armed.copy(releaseDate = "2020-01-01"), now),
        )
    }

    @Test
    fun aSnoozeMissedWhileThePhoneWasOffIsDueOnceSoonAfter() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        val fireAt = armed.exactAt!!
        // The alarm time passed with no delivery (phone off, or a failed post):
        // the scheduler re-plans it as a catch-up instead of dropping it.
        assertEquals(SnoozePlan.Schedulable.Late, SnoozePlan.schedulable(armed, fireAt))
        assertEquals(
            SnoozePlan.Schedulable.Late,
            SnoozePlan.schedulable(armed, fireAt + 86_400_000L),
        )
        // Unlike a date-only entry, the release date does not matter.
        assertEquals(
            SnoozePlan.Schedulable.Late,
            SnoozePlan.schedulable(armed.copy(releaseDate = "2020-01-01"), fireAt + 86_400_000L),
        )
    }

    @Test
    fun aRefreshDoesNotReplaceAPendingSnooze() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        val refreshed = release.copy(
            title = "Winterfell (new)",
            subtitle = "S1E1 updated",
            exactAt = 1_900_000_000_000L,
            exactSource = "tvmaze",
            firedAt = null,
        )
        assertTrue(SnoozePlan.pendingSnoozeWins(armed, refreshed))
        // An ordinary row is refreshed as before; another release's row never
        // counts as the same pending snooze.
        assertFalse(SnoozePlan.pendingSnoozeWins(release, refreshed))
        assertFalse(SnoozePlan.pendingSnoozeWins(null, refreshed))
        assertFalse(SnoozePlan.pendingSnoozeWins(armed, refreshed.copy(releaseDate = "2027-01-02")))
        // Once delivered the refresh applies again.
        val delivered = SnoozePlan.deliveredStored(armed, now + 3600L * 1000L + 10L)
        assertFalse(SnoozePlan.pendingSnoozeWins(delivered, refreshed))
    }

    @Test
    fun aPendingSnoozeSurvivesAnUpsertThatNoLongerListsIt() {
        val now = 1_800_000_500_000L
        val armed = SnoozePlan.arm(release, delaySeconds = 3600, now = now)
        // UpSert's removal step must skip a pending snooze even when the new
        // calendar has forgotten the release (e.g. it passed midnight).
        assertTrue(SnoozePlan.survivesRefresh(armed))
        assertTrue(SnoozePlan.survivesRefresh(armed.copy(releaseDate = "2020-01-01")))
        // Ordinary rows are removed as before; a delivered snooze too.
        assertFalse(SnoozePlan.survivesRefresh(release))
        assertFalse(SnoozePlan.survivesRefresh(release.copy(firedAt = null)))
        assertFalse(
            SnoozePlan.survivesRefresh(
                SnoozePlan.deliveredStored(armed, now + 3600L * 1000L + 10L),
            ),
        )
    }

    @Test
    fun aSeriesReminderSnoozedFromTheTestLabStaysATest() {
        val test = CalendarNotificationEntry(
            key = "test:abc",
            mediaType = "movie",
            title = "Test release",
            subtitle = "Test notification",
            releaseDate = "2027-01-01",
            exactAt = 1L,
            exactSource = "test",
            origin = CalendarNotificationStore.ORIGIN_TEST,
        )
        val armed = SnoozePlan.arm(test, delaySeconds = 3600, now = 10L)
        assertEquals(CalendarNotificationStore.ORIGIN_TEST, armed.origin)
        assertEquals(3_600_010L, armed.exactAt)
        assertEquals("test:abc", armed.key)
    }
}
