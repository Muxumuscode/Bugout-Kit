package io.github.muxumuscode.bugoutmux

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Real release names and the version each app reports on a phone (December 2026). */
class VersionsTest {
    private fun st(tag: String?, ver: String?, file: String = "a.apk", code: Long = 1, size: Long = 10, here: Long = 20) = Versions.status(tag, file, size, ver, code, here)

    @Test fun sameVersionUnderDifferentNames() {
        assertEquals("current", st("4.6.3", "4.6.3"))                              // KeePassDX
        assertEquals("current", st("2026.12.26-2-android", "2026.12.26-2-Web"))    // Organic Maps, own site
        assertEquals("current", st("2026.12.26-2-android", "2026.12.26-2-Google")) // Organic Maps, Play
        assertEquals("current", st("v1.7.5", "1.7.5"))                             // Material Files
        assertEquals("current", st("v2.8.5", "2.8.5 (29323272) fdroid"))           // Meshtastic
        assertEquals("current", st("BETA-99.0.5", "99.0.5", "meshcore-open-99.0.5+31-android-auto.apk", 31))
        assertEquals("current", st("v2026.12.31", "2026.12.31"))                   // Bugout Kit
    }
    @Test fun newerVersions() {
        assertEquals("new", st("v2.8.6", "2.8.5 (29323272) fdroid"))
        assertEquals("new", st("2026.12.26-2-android", "2026.12.26-1-Web"))
        assertEquals("new", st("2026.12.26-2-android", "2026.12.9-7-Web"))
        assertEquals("new", st("v1.10.0", "1.9.9"))
        assertEquals("new", st("BETA-99.0.5", "99.0.5", "meshcore-open-99.0.5+32-android-auto.apk", 31))
    }
    @Test fun neverOffersAnOlderOne() { assertEquals("current", st("v2.8.5", "2.8.6")); assertEquals("current", st("v1.7", "1.7.0")) }
    @Test fun noVersionToCompare() {
        assertEquals("unknown", st(null, "1.5.24")); assertEquals("unknown", st("", "1.5.24")); assertEquals("unknown", st("v2", null))
        assertEquals("current", st(null, "1.5.24", size = 50686498, here = 50686498))   // the same file as the published one
    }
    @Test fun cleanNumbers() {
        assertEquals("2026.12.26-2", Versions.clean("2026.12.26-2-android")); assertEquals("2.8.5", Versions.clean("2.8.5 (29323272) fdroid"))
        assertNull(Versions.clean("latest")); assertTrue(Versions.compare("1.2", "1.2.1")!! < 0)
    }
}
