package io.github.muxumuscode.bugoutmux

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File

/** Lets a PDF reader open the Guide and Cheat Sheet from the drive or pocket pack (read-only, only files we hand out). */
class DocProvider : ContentProvider() {
    companion object {
        const val AUTHORITY = "io.github.muxumuscode.bugoutmux.docs"
        private val shared = mutableMapOf<String, File>()
        fun share(f: File): Uri { val key = f.name.replace(Regex("[^A-Za-z0-9._-]"), "_"); synchronized(shared) { shared[key] = f }; return Uri.parse("content://$AUTHORITY/$key") }
        private fun get(uri: Uri) = synchronized(shared) { shared[uri.lastPathSegment] }
    }
    override fun onCreate() = true
    override fun getType(uri: Uri) = when (get(uri)?.extension?.lowercase()) { "pdf" -> "application/pdf"; "epub" -> "application/epub+zip"; "htm", "html" -> "text/html"; "apk" -> "application/vnd.android.package-archive"; else -> "text/plain" }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
        ParcelFileDescriptor.open(get(uri) ?: throw java.io.FileNotFoundException(), ParcelFileDescriptor.MODE_READ_ONLY)
    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? {
        val f = get(uri) ?: return null
        return MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).apply { addRow(arrayOf(f.name, f.length())) }
    }
    override fun insert(uri: Uri, v: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0
}
