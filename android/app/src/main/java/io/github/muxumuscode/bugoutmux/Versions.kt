package io.github.muxumuscode.bugoutmux

/**
 * Version numbers as people publish them: "v1.7.5", "2.8.5 (29323272) fdroid", "2026.12.26-2-android", "BETA-99.0.5".
 * Only the number part counts, so an app installed from any store compares with its project's newest release.
 */
object Versions {
    private val num = Regex("\\d+(?:\\.\\d+)+(?:-\\d+(?![\\w.]))?")
    /** The number part ("2026.12.26-2"), or null when there is none. */
    fun clean(s: String?): String? = s?.let { num.find(it)?.value }
    /** Above 0: a is newer. 0: the same. Below 0: a is older. Null: one of them has no version number. */
    fun compare(a: String?, b: String?): Int? {
        val x = clean(a)?.split('.', '-')?.map { it.toLongOrNull() ?: 0L } ?: return null
        val y = clean(b)?.split('.', '-')?.map { it.toLongOrNull() ?: 0L } ?: return null
        for (i in 0 until maxOf(x.size, y.size)) { val d = x.getOrElse(i) { 0L }.compareTo(y.getOrElse(i) { 0L }); if (d != 0) return d }
        return 0
    }
    /** Is the published edition newer than the one here? new, current, or unknown when nothing can be compared.
     *  Same version with a higher build number in the file name ("app-99.0.5+32-android.apk") is newer too. */
    fun status(tag: String?, file: String, size: Long, hereVer: String?, hereCode: Long, hereSize: Long): String {
        if (size > 0 && size == hereSize) return "current"   // the very same file
        val c = compare(tag, hereVer) ?: return "unknown"
        if (c != 0) return if (c > 0) "new" else "current"
        val build = Regex("\\+(\\d+)(?!\\d)").find(file)?.groupValues?.get(1)?.toLongOrNull()
        return if (build != null && build > hereCode) "new" else "current"
    }
}
