package io.flowdrop.flowdrop

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileNotFoundException
import java.util.LinkedHashMap
import java.util.Locale
import java.util.UUID

/** Each explicitly opened file receives a random, read-only content URI.
 *  No directory, arbitrary path or write access is exposed to other apps.
 */
class ReceivedFileProvider : ContentProvider() {
    companion object {
        private val files = LinkedHashMap<String, File>()

        @Synchronized
        fun register(context: Context, path: String): Uri {
            val file = File(path).canonicalFile
            if (!file.isFile || !file.canRead()) throw FileNotFoundException("File is missing.")
            val token = UUID.randomUUID().toString()
            if (files.size >= 128) files.remove(files.keys.first())
            files[token] = file
            return Uri.Builder().scheme("content")
                .authority(context.packageName + ".received")
                .appendPath(token).appendPath(file.name).build()
        }

        @Synchronized
        private fun lookup(uri: Uri): File {
            val segments = uri.pathSegments
            if (segments.size != 2) throw FileNotFoundException("Invalid URI.")
            val file = files[segments[0]] ?: throw FileNotFoundException("Open the file again in FlowDrop.")
            if (segments[1] != file.name || !file.isFile || file.canonicalFile != file) {
                throw FileNotFoundException("File is missing or has moved.")
            }
            return file
        }
    }

    override fun onCreate(): Boolean = true

    override fun getType(uri: Uri): String {
        val extension = lookup(uri).extension.lowercase(Locale.ROOT)
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: "application/octet-stream"
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                       selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        val file = lookup(uri)
        val columns = projection?.filter {
            it == OpenableColumns.DISPLAY_NAME || it == OpenableColumns.SIZE
        }?.toTypedArray() ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        return MatrixCursor(columns).apply {
            addRow(columns.map { if (it == OpenableColumns.DISPLAY_NAME) file.name else file.length() })
        }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("Read-only access.")
        return ParcelFileDescriptor.open(lookup(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
    override fun update(uri: Uri, values: ContentValues?, selection: String?,
                        selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int =
        throw UnsupportedOperationException()
}
