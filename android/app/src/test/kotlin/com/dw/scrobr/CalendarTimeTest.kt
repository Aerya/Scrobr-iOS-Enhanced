package com.dw.scrobr

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class CalendarTimeTest {
    @Test
    fun parsesUtcWithAndWithoutDesignator() {
        val withZ = CalendarTime.parseIsoMillis("2026-12-04T09:30:00Z")
        val withoutZ = CalendarTime.parseIsoMillis("2026-12-04T09:30:00")
        assertNotNull(withZ)
        assertEquals(withZ, withoutZ)
    }

    @Test
    fun parsesOffsetAndFractionalSeconds() {
        val utc = CalendarTime.parseIsoMillis("2026-12-04T09:30:00.250Z")
        val offset = CalendarTime.parseIsoMillis("2026-12-04T15:00:00.250+05:30")
        assertEquals(utc, offset)
    }

    @Test
    fun rejectsDateOnlyAndGarbage() {
        assertNull(CalendarTime.parseIsoMillis("2026-12-04"))
        assertNull(CalendarTime.parseIsoMillis("not a date"))
        assertNull(CalendarTime.parseIsoMillis(null))
    }

    @Test
    fun clampsMinutesAfterMidnight() {
        val last = CalendarTime.millisAtLocal("2026-12-04", 24 * 60 - 1)
        val clamped = CalendarTime.millisAtLocal("2026-12-04", 5000)
        val first = CalendarTime.millisAtLocal("2026-12-04", 0)
        val negative = CalendarTime.millisAtLocal("2026-12-04", -5)
        assertNotNull(last)
        assertNotNull(clamped)
        assertNotNull(first)
        assertNotNull(negative)
        assertEquals(last, clamped)
        assertEquals(first, negative)
    }
}
