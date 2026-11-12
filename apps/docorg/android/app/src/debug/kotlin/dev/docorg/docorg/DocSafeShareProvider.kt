package dev.docorg.docorg

import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileNotFoundException

/** Read-only, expiring grants for explicitly shared, fully verified originals.
 * The wallet/encryption directories are never part of this provider's roots.
 */
class DocSafeShareProvider : FileProvider() {
    companion object { const val TTL_MILLIS = 10 * 60 * 1000L }
    private fun live(uri: Uri) {
        val parts = uri.pathSegments
        if (parts.size != 3 || parts[0] != "original" || !parts[1].matches(Regex("[0-9a-f]{32}")))
            throw FileNotFoundException("Share expired")
        val root = File(context!!.cacheDir, "docsafe-share").canonicalFile
        val file = File(File(root, parts[1]), parts[2]).canonicalFile
        val age = System.currentTimeMillis() - file.lastModified()
        if (!file.isFile || file.parentFile?.parentFile != root || age !in 0..TTL_MILLIS)
            throw FileNotFoundException("Share expired")
    }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        live(uri)
        return super.openFile(uri, mode) ?: throw FileNotFoundException("Share unavailable")
    }
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        live(uri)
        return super.query(uri, projection, selection, selectionArgs, sortOrder)
    }
    override fun getType(uri: Uri): String { live(uri); return super.getType(uri) ?: "application/octet-stream" }
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = throw SecurityException("Read only")
    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw SecurityException("Read only")
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = throw SecurityException("Read only")
}
