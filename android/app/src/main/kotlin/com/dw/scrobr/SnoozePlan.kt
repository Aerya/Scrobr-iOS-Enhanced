package com.dw.scrobr

/**
 * How a snoozed release is stored, scheduled and delivered. Pure so the rules
 * can be tested without Android: a snooze keeps the original row (key, origin,
 * title, text and media ids) and only moves its alarm, so it is never posted
 * as a "Test ·" notification or stripped of the ids that tap and mark watched
 * need, and a second snooze of the re-posted notification works the same way.
 */
object SnoozePlan {
    /** exactSource value of a row whose alarm was moved by a snooze. */
    const val SOURCE = "snooze"

    /**
     * The row to store while the snoozed alarm is pending: same key, origin,
     * title, text and ids; the alarm moves to [now] + delay. firedAt is set
     * so the refresh chain does not add a second alarm.
     */
    fun arm(
        entry: CalendarNotificationEntry,
        delaySeconds: Int,
        now: Long,
    ): CalendarNotificationEntry {
        val at = now + delaySeconds.coerceAtLeast(0).toLong() * 1000L
        return entry.copy(
            exactAt = at,
            exactSource = SOURCE,
            firedAt = now,
            updatedAt = now,
        )
    }

    /** Whether [entry] is waiting for a snoozed alarm. */
    fun isSnoozed(entry: CalendarNotificationEntry): Boolean =
        entry.exactSource == SOURCE

    /** The row the snoozed alarm posts: the same release, no longer fired. */
    fun delivered(entry: CalendarNotificationEntry): CalendarNotificationEntry =
        entry.copy(firedAt = null)

    /**
     * The complete row the store keeps after a snoozed alarm delivered at
     * [now]: the snooze state is cleared and the row stays fired, so it can
     * be pruned, schedulable() says Never, and a later alarm for the release
     * is an ordinary alarm again. The receiver stores exactly this.
     */
    fun deliveredStored(
        entry: CalendarNotificationEntry,
        now: Long,
    ): CalendarNotificationEntry = entry.copy(
        firedAt = now,
        exactSource = null,
        updatedAt = now,
    )

    /**
     * Whether the store's prune must keep [entry]: a snoozed row is already
     * marked fired, but its alarm has not delivered yet. A delivered snooze
     * has lost its snooze state and is pruned like any other fired row.
     */
    fun keepsEntry(entry: CalendarNotificationEntry): Boolean = isSnoozed(entry)

    /**
     * A calendar refresh must not replace a pending snooze: while the snoozed
     * alarm still waits, the old row and its alarm time win.
     */
    fun pendingSnoozeWins(
        old: CalendarNotificationEntry?,
        incoming: CalendarNotificationEntry,
    ): Boolean = old != null && isSnoozed(old) && old.releaseDate == incoming.releaseDate

    /**
     * Whether a pending snooze survives a fresh calendar that no longer lists
     * it at all (upsert's removal step): always, whichever date the release
     * had, until the alarm delivers or the account's reminders are cleared
     * (clearEntries on logout, account switch).
     */
    fun survivesRefresh(entry: CalendarNotificationEntry): Boolean = isSnoozed(entry)

    /**
     * Whether [entry] should get an alarm at [now]:
     * - an unfired entry is NOT decided here: the caller uses firePlanOrNull
     *   exactly as before (exact times within the horizon, the date/fallback
     *   plan and the catch-up window), so ordinary exact releases are never
     *   changed by snoozing;
     * - a snoozed entry whose alarm is still ahead always gets it at its
     *   exact time, whatever its release date: app starts, calendar syncs,
     *   reboots and 6-hour refreshes re-arm the same alarm instead of
     *   cancelling the snooze;
     * - a snoozed entry whose time already passed (the phone was off or a
     *   delivery failed) is due: the caller schedules it once at now + the
     *   catch-up delay;
     * - a delivered snooze or a fired entry gets nothing.
     */
    fun schedulable(entry: CalendarNotificationEntry, now: Long): Schedulable {
        if (entry.firedAt == null) return Schedulable.ByPlan
        if (!isSnoozed(entry)) return Schedulable.Never
        val exact = entry.exactAt ?: return Schedulable.Never
        return if (exact > now) Schedulable.At(exact) else Schedulable.Late
    }

    sealed class Schedulable {
        /** Unfired: firePlanOrNull decides, as on main. */
        object ByPlan : Schedulable()

        /** A pending snooze: schedule at [at]. */
        data class At(val at: Long) : Schedulable()

        /** A missed snooze: schedule once at now + delay. */
        object Late : Schedulable()

        object Never : Schedulable()
    }
}
