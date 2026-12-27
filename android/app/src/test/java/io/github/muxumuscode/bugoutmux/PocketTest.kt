package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowNetworkCapabilities
import org.robolectric.shadows.ShadowStatFs
import java.io.File
import java.nio.file.Files

/** The phone offers the same library as the PC, and copies, downloads and removes it. Uses the real download list. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class PocketTest {
    private lateinit var drive: File
    private val pocket get() = Pocket.target()
    private fun item(id: String): JSONObject { val a = JSONObject(Pocket.state()).getJSONArray("items"); return (0 until a.length()).map { a.getJSONObject(it) }.first { it.getString("id") == id } }
    private fun waitJobs(sec: Int = 30) { for (i in 0 until sec * 10) { if (!Pocket.busy) return; Thread.sleep(100) }; fail("still busy: ${Pocket.summary()}") }
    private fun lastJob(id: String): JSONObject { val a = JSONObject(Pocket.state()).getJSONArray("jobs"); return (0 until a.length()).map { a.getJSONObject(it) }.last { it.getString("item") == id } }
    private fun space(gb: Long) { ShadowStatFs.reset(); ShadowStatFs.registerStats(pocket.absolutePath, (gb * 262144).toInt(), (gb * 262144).toInt(), (gb * 262144).toInt()) }

    @Before fun setUp() {
        val app: Context = RuntimeEnvironment.getApplication()
        drive = Files.createTempDirectory("drive").toFile()
        Pocket.app = app; Pocket.drive = { drive }; Pocket.ram = { 7.5 }; Pocket.readsAll = { false }
        val cm = app.getSystemService(ConnectivityManager::class.java); val nc = ShadowNetworkCapabilities.newInstance()
        shadowOf(nc).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET); shadowOf(cm).setNetworkCapabilities(cm.activeNetwork, nc)
        space(200)
    }
    @After fun tearDown() { Pocket.cancel(); waitJobs(); drive.deleteRecursively(); pocket.deleteRecursively() }

    @Test fun offersEverythingThePcOffers() {
        val packs = JSONObject(RuntimeEnvironment.getApplication().assets.open("web/catalog.json").bufferedReader().readText()).getJSONArray("packs")
        val items = Pocket.items()
        for (i in 0 until packs.length()) { val p = packs.getJSONObject(i)
            if (p.getString("cat") == "library") assertTrue(p.getString("id"), items.any { it.pack == p.getString("id") }) }
        assertEquals("every id once", items.size, items.map { it.id }.distinct().size)
        assertTrue(items.filter { it.kind in listOf("book", "docs") }.all { it.size > 0 && it.en.isNotEmpty() && it.es.isNotEmpty() })
        // The essentials stay small; the big books are marked.
        assertTrue(items.filter { it.kind == "book" && !it.extra }.sumOf { it.size } < 1_500_000_000L)
        assertTrue(items.first { it.id == "book:wikipedia_en_all_nopic" }.extra)
        assertFalse("35B is not for phones", items.any { it.id == "ai-35b" })
        assertFalse("9B needs 11 GB", item("ai-9b").getBoolean("fits")); assertTrue(item("ai-4b").getBoolean("fits"))
    }

    @Test fun copiesFromTheDriveAndRemoves() {
        val name = "wikipedia_en_all_nopic_2026-06.zim"
        File(drive, "Knowledge").mkdirs(); File(drive, "Knowledge/$name").writeBytes(ByteArray(300_000) { (it % 251).toByte() })
        val w = Pocket.items().first { it.kind == "docs" }; val bd = File(drive, "Knowledge/Books/${w.folder}").apply { mkdirs() }
        w.parts.drop(1).forEach { File(bd, it).writeText("pdf $it") }
        assertTrue("a book with a missing part is not offered", item(w.id).isNull("drive"))
        File(bd, w.parts[0]).writeText("pdf first")
        assertEquals("ok", Pocket.get(listOf("book:wikipedia_en_all_nopic", w.id), "drive")); waitJobs()
        assertEquals(lastJob(w.id).toString(), "done", lastJob(w.id).getString("state"))
        assertArrayEquals(File(drive, "Knowledge/$name").readBytes(), File(pocket, name).readBytes())
        assertEquals(w.parts.toSet(), File(pocket, "Books/${w.folder}").list()!!.toSet())
        assertEquals(name, item("book:wikipedia_en_all_nopic").getJSONObject("have").getString("name")); assertFalse(item(w.id).isNull("have"))
        File(pocket, "Books/${w.folder}/mine.pdf").writeText("yours")
        assertEquals("ok", Pocket.remove(w.id)); assertTrue(item(w.id).isNull("have"))
        assertEquals("your own file stays", listOf("mine.pdf"), File(pocket, "Books/${w.folder}").list()!!.toList())
        assertEquals("ok", Pocket.remove("book:wikipedia_en_all_nopic")); assertFalse(File(pocket, name).exists())
    }

    @Test fun saysWhenThereIsNoRoom() {
        space(20); assertTrue(Pocket.get(listOf("book:wikipedia_en_all_nopic"), "drive").startsWith("Not enough space"))
        assertFalse(Pocket.busy)
    }

    @Test fun downloadsForReal() {
        assumeTrue(System.getenv("BUGOUT_NET") == "1")
        val w = Pocket.items().first { it.kind == "docs" }
        // Half of the water book is already here: it must resume, and still pass the publisher's checksum.
        assertEquals("ok", Pocket.get(listOf("book:zimgit-water_en"), "net")); waitJobs(120)
        assertEquals(lastJob("book:zimgit-water_en").toString(), "done", lastJob("book:zimgit-water_en").getString("state"))
        val f = Pocket.local(Pocket.items().first { it.id == "book:zimgit-water_en" })!!; val all = f.readBytes()
        f.delete(); File(f.path + ".part").writeBytes(all.copyOf(all.size / 2))
        assertEquals("ok", Pocket.get(listOf("book:zimgit-water_en", w.id), "net")); waitJobs(180)
        assertArrayEquals(all, f.readBytes())
        assertEquals(lastJob(w.id).toString(), "done", lastJob(w.id).getString("state"))
        File(pocket, "Books/${w.folder}").listFiles()!!.let { fs -> assertEquals(w.parts.size, fs.size); assertTrue(fs.all { x -> String(x.inputStream().use { it.readNBytes(4) }) == "%PDF" }) }
    }
}
