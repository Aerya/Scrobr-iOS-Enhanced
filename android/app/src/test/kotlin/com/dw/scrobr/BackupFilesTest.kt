package com.dw.scrobr

import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BackupFilesTest {
    private val tag = BackupFiles.serverTag("https://scrob.example")!!
    private val otherTag = BackupFiles.serverTag("https://other.example")!!

    /** First 8 hex digits of SHA-256 over the normalised server address. */
    private fun hashOf(serverUrl: String): String {
        val address = WatchMarkPlan.normalizeServer(serverUrl)!!
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(address.toByteArray(StandardCharsets.UTF_8))
        return digest.take(4).joinToString("") { "%02x".format(it) }
    }

    @Test
    fun tagIsAReadableFragmentPlusTheAddressHash() {
        // https://scrob.example is already normalised.
        assertEquals("scrob.example-" + hashOf("https://scrob.example"), tag)
        assertEquals(8, tag.substringAfterLast('-').length)
        assertTrue(Regex("[a-z0-9.-]+-[0-9a-f]{8}").matches(tag))

        // Lowercased host, no trailing slash and no /api/proxy: the same
        // normalised address, so the same tag. Dart keeps an explicit port as
        // written, so :443 is a different normalised address (and hash).
        assertEquals(tag, BackupFiles.serverTag("https://SCROB.example/"))
        val explicitPort = BackupFiles.serverTag("https://scrob.example:443")!!
        assertEquals(
            "scrob.example-" + hashOf("https://scrob.example:443"),
            explicitPort,
        )
        assertEquals(tag, BackupFiles.serverTag("scrob.example"))
        // Scheme is part of the normalised address, so http and https differ.
        assertNotEquals(tag, BackupFiles.serverTag("http://scrob.example"))
        assertEquals(tag, BackupFiles.serverTag("  https://scrob.example/api/proxy  "))

        // An unusual port shows in the lowercase fragment and the address.
        val port = BackupFiles.serverTag("https://scrob.example:8443")!!
        assertTrue(port.startsWith("scrob.example-p8443-"))
        assertEquals(hashOf("https://scrob.example:8443"), port.substringAfterLast('-'))
        val ip = BackupFiles.serverTag("http://192.168.1.10:8080")!!
        assertTrue(ip.startsWith("192.168.1.10-p8080-"))
        assertEquals(hashOf("http://192.168.1.10:8080"), ip.substringAfterLast('-'))

        // User info never reaches the name (the fragment is host and port
        // only); the hash covers the normalised address like Dart does.
        val withUser = BackupFiles.serverTag("https://user:pw@scrob.example/path")!!
        assertTrue(withUser.startsWith("scrob.example-"))
        assertTrue(regexSafe(withUser))
        assertFalse(withUser.contains("pw"))
        assertEquals(
            "scrob.example-" + hashOf("https://user:pw@scrob.example/path"),
            withUser,
        )
        assertEquals(
            "scrob.example-" + hashOf("https://scrob.example/path"),
            BackupFiles.serverTag("https://scrob.example/path"),
        )

        assertNull(BackupFiles.serverTag(""))
        assertNull(BackupFiles.serverTag("   "))
        assertNull(BackupFiles.serverTag("not a url"))
        assertNull(BackupFiles.serverTag(null))
    }

    private fun regexSafe(tag: String): Boolean =
        Regex("[a-z0-9.-]+").matches(tag)

    @Test
    fun twoServersSharingAFragmentOrAPathNeverShareATag() {
        // Same first 40 characters of the host, different hosts.
        val a = BackupFiles.serverTag("https://scrob-long-self-hosted-service-name.example-a")!!
        val b = BackupFiles.serverTag("https://scrob-long-self-hosted-service-name.example-b")!!
        assertNotEquals(a, b)
        assertEquals(
            hashOf("https://scrob-long-self-hosted-service-name.example-a"),
            a.substringAfterLast('-'),
        )
        // Both fragments are cut at the same 40 characters, so only the hash
        // can tell them apart, and the full addresses differ.
        assertEquals(a.substringBeforeLast('-'), b.substringBeforeLast('-'))

        // One host, two reverse-proxy paths: different servers.
        val one = BackupFiles.serverTag("https://example.com/scrob-one")!!
        val two = BackupFiles.serverTag("https://example.com/scrob-two")!!
        assertEquals(one.substringBeforeLast('-'), two.substringBeforeLast('-'))
        assertNotEquals(one, two)
        assertEquals(hashOf("https://example.com/scrob-one"), one.substringAfterLast('-'))
        assertEquals(hashOf("https://example.com/scrob-two"), two.substringAfterLast('-'))

        // Pruning for one path never lists the other path's backups.
        val names = listOf(
            BackupFiles.nameFor(one, "20270101-0300"),
            BackupFiles.nameFor(two, "20270101-0400"),
            BackupFiles.nameFor(two, "20270102-0400"),
        )
        val doomed = BackupFiles.toPrune(names, one, keep = 1)
        assertTrue(doomed.isEmpty())
        assertEquals(
            listOf(BackupFiles.nameFor(two, "20270101-0400")),
            BackupFiles.toPrune(names, two, keep = 1),
        )
    }

    @Test
    fun namesRoundTrip() {
        val name = BackupFiles.nameFor(tag, "20270101-0300")
        assertEquals("scrobr-backup-$tag-20270101-0300.bak", name)
        assertEquals("20270101-0300", BackupFiles.stampOf(name, tag))
        assertEquals("$name.part", BackupFiles.tempNameFor(name))
        assertTrue(BackupFiles.isTemp(BackupFiles.tempNameFor(name)))
        assertFalse(BackupFiles.isTemp(name))
        assertTrue(BackupFiles.isSchemeName(name))
        assertFalse(BackupFiles.isSchemeName(BackupFiles.tempNameFor(name)))
        assertFalse(BackupFiles.isSchemeName("scrobr-backup-20270101-0300.bak"))
        assertFalse(
            BackupFiles.isSchemeName("scrobr-backup-other.example-20270101-0300.bak"),
        )
        assertFalse(BackupFiles.isSchemeName(null))
    }

    @Test
    fun onlySameServerBackupsOfThisSchemeArePruned() {
        val names = listOf(
            BackupFiles.nameFor(tag, "20270101-0300"),
            BackupFiles.nameFor(tag, "20270102-0300"),
            BackupFiles.nameFor(tag, "20270103-0300"),
            // Legacy name from older versions: server unknown.
            "scrobr-backup-20270104-0300.bak",
            // Same server name but no address hash: not this scheme.
            "scrobr-backup-$tag-2027-01-05.bak",
            "scrobr-backup-scrob.example-20270106-0300.bak",
            // Another server.
            BackupFiles.nameFor(otherTag, "20270106-0300"),
            // Another server whose host shares our readable prefix.
            BackupFiles.nameFor(tag + "x", "20270107-0300"),
            // Temporary files are never pruned as backups here.
            BackupFiles.nameFor(tag, "20270108-0300") + ".part",
            "unrelated.txt",
            null,
            ".bak",
        )
        val doomed = BackupFiles.toPrune(names, tag, keep = 2)
        assertEquals(
            listOf(BackupFiles.nameFor(tag, "20270101-0300")),
            doomed,
        )
    }

    @Test
    fun nothingIsPrunedBelowTheKeepCount() {
        val names = listOf(
            BackupFiles.nameFor(tag, "20270101-0300"),
            "scrobr-backup-20260101-0300.bak",
            "notes.txt",
        )
        assertTrue(BackupFiles.toPrune(names, tag, keep = 3).isEmpty())
        // One same-server file is the newest and stays; a legacy file is
        // never judged, so nothing is deleted.
        assertTrue(BackupFiles.toPrune(names, tag, keep = 1).isEmpty())
        // keep is clamped to 100 on the high side like the worker does; a
        // value below 1 is treated as 1, so one same-server file stays.
        assertTrue(BackupFiles.toPrune(names, tag, keep = 0).isEmpty())
        assertTrue(BackupFiles.toPrune(names, tag, keep = 100).isEmpty())
        // 105 same-server files with real, increasing dates; keep 1000 is
        // clamped to 100, so the 5 oldest are the ones to delete.
        val many = (1..105).map { n ->
            val stamp = java.text.SimpleDateFormat("yyyyMMdd-HHmm", java.util.Locale.US)
                .format(java.util.Date(1_800_000_000_000L + n * 86_400_000L))
            BackupFiles.nameFor(tag, stamp)
        }
        val oldest = many.first()
        val pruned = BackupFiles.toPrune(many, tag, keep = 1000)
        assertEquals(5, pruned.size)
        assertTrue(oldest in pruned)
        assertFalse(many.last() in pruned)
    }

    @Test
    fun aMissingTagOrUnknownServerPrunesNothing() {
        val names = listOf(BackupFiles.nameFor(tag, "20270101-0300"))
        assertTrue(BackupFiles.toPrune(names, "default", keep = 1).isEmpty())
        assertTrue(BackupFiles.toPrune(names, "", keep = 1).isEmpty())
        assertNull(BackupFiles.stampOf(names.first(), "scrob"))
        assertNull(BackupFiles.stampOf(null, tag))
        assertNotNull(BackupFiles.stampOf(names.first(), tag))
    }

    @Test
    fun tagOfReadsTheTagBackFromFinishedAndTemporaryNames() {
        val name = BackupFiles.nameFor(tag, "20270101-0300")
        assertEquals(tag, BackupFiles.tagOf(name))
        assertEquals(tag, BackupFiles.tagOf(name + ".part"))
        assertEquals(otherTag, BackupFiles.tagOf(BackupFiles.nameFor(otherTag, "20270101-0300")))
        assertNull(BackupFiles.tagOf("scrobr-backup-20270101-0300.bak"))
        assertNull(BackupFiles.tagOf("scrobr-backup-20270101-0300.bak.part"))
        assertNull(BackupFiles.tagOf("scrobr-backup-scrob.example-20270101-0300.bak"))
        assertNull(BackupFiles.tagOf("unrelated.txt"))
        assertNull(BackupFiles.tagOf(".part"))
        assertNull(BackupFiles.tagOf(null))
    }

    @Test
    fun lengthVerdictAcceptsUnknownSizesAndRejectsMismatches() {
        // A reported positive length must equal what was written.
        assertTrue(BackupFiles.lengthVerdict(1200L, 1200L, null))
        assertFalse(BackupFiles.lengthVerdict(1199L, 1200L, null))
        assertFalse(BackupFiles.lengthVerdict(1201L, 1200L, 1200L))
        // Reported 0: count the bytes when the document can be reopened, and
        // trust the cleanly closed stream when it cannot.
        assertTrue(BackupFiles.lengthVerdict(0L, 1200L, 1200L))
        assertFalse(BackupFiles.lengthVerdict(0L, 1200L, 900L))
        assertTrue(BackupFiles.lengthVerdict(0L, 1200L, null))
        // Reported -1 (unknown size): same rule.
        assertTrue(BackupFiles.lengthVerdict(-1L, 1200L, 1200L))
        assertFalse(BackupFiles.lengthVerdict(-1L, 1200L, 0L))
        assertTrue(BackupFiles.lengthVerdict(-1L, 1200L, null))
    }

    @Test
    fun staleTempsAreOnlyThisServersPartFilesOlderThanADay() {
        val base = BackupFiles.parseStampMillis("20270110-0300")!!
        val day = 24L * 60 * 60 * 1000L
        fun stampAt(millis: Long): String =
            java.text.SimpleDateFormat("yyyyMMdd-HHmm", java.util.Locale.US)
                .format(java.util.Date(millis))
        val oldPart = BackupFiles.nameFor(tag, stampAt(base - 25 * 60 * 60 * 1000L)) + ".part"
        val freshPart = BackupFiles.nameFor(tag, stampAt(base - 23 * 60 * 60 * 1000L)) + ".part"
        val oldFinished = BackupFiles.nameFor(tag, stampAt(base - 48 * 60 * 60 * 1000L))
        val longAgo = stampAt(base - 48 * 60 * 60 * 1000L)
        val otherServerPart = BackupFiles.nameFor(otherTag, longAgo) + ".part"
        val legacyPart = "scrobr-backup-" + stampAt(base - 48 * 60 * 60 * 1000L) + ".bak.part"
        val samePrefixOtherTag = BackupFiles.nameFor(tag + "x", longAgo) + ".part"
        val names = listOf(
            oldPart, freshPart, oldFinished, otherServerPart, legacyPart,
            samePrefixOtherTag, "unrelated.part", null,
        )
        assertEquals(listOf(oldPart), BackupFiles.staleTemps(names, tag, base))
        // For the other server only its own part file is stale; our old file
        // and the legacy part file are not its business.
        assertEquals(
            listOf(otherServerPart),
            BackupFiles.staleTemps(names, otherTag, base),
        )
        // The boundary: exactly 24 hours is not "more than 24 hours".
        val exact = BackupFiles.nameFor(tag, "20270109-0300") + ".part"
        assertEquals(emptyList<String>(), BackupFiles.staleTemps(listOf(exact), tag, base, day))
        assertEquals(listOf(exact), BackupFiles.staleTemps(listOf(exact), tag, base + 60_000L, day))
        // A stamp that is not a real date is never parsed into a deletion.
        val impossible = "scrobr-backup-$tag-20271399-0300.bak.part"
        assertNull(BackupFiles.parseStampMillis("20271399-0300"))
        assertEquals(
            emptyList<String>(),
            BackupFiles.staleTemps(listOf(impossible), tag, base + 365 * day),
        )
    }
}
