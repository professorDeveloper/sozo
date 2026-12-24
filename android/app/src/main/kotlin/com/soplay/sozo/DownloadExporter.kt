package com.soplay.sozo

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import java.io.File
import java.io.OutputStream

/**
 * Copies a finished download out of the app's private storage and into the
 * device's shared Downloads folder.
 *
 * ## Why this exists
 *
 * Everything Sozo downloads lands under `getExternalFilesDir` — app-private
 * storage. That is the right place for it while the app owns it: no permission
 * is needed to write there, and Android cleans it up on uninstall.
 *
 * It is the wrong place the moment somebody wants to do anything else with the
 * file. Nothing else can see it: not the system file manager, not a USB cable,
 * not VLC, not the "share to" sheet of another app. People download an episode
 * for a flight, then find there is no way to get it onto a laptop, and the
 * honest answer used to be that the file is only reachable by uninstalling the
 * app, which deletes it.
 *
 * This copies rather than moves, and does so deliberately: the app's own
 * offline library keeps working from the private copy, so exporting cannot
 * break playback of something already downloaded. The cost is disk space, and
 * it is the user's choice to spend it.
 *
 * ## Why MediaStore rather than a path
 *
 * Since Android 10 an app cannot simply write into `/sdcard/Download` — scoped
 * storage forbids it and `WRITE_EXTERNAL_STORAGE` no longer grants it. The
 * MediaStore Downloads collection is the supported route and needs no runtime
 * permission at all. Below Android 10 there is no MediaStore Downloads
 * collection, so the legacy path is used instead; that branch is why the
 * manifest still declares the storage permission with a `maxSdkVersion`. On
 * Android 6 through 9 that declaration alone is not enough — the user has to
 * agree to it — so the legacy path checks the grant and says what is missing
 * instead of letting `mkdirs()` fail with a bare EACCES that reads, to the
 * person who tapped Export, as the feature simply not working.
 */
object DownloadExporter {

    /**
     * Copies [sourcePath] into the public Downloads folder as [displayName].
     *
     * Returns the user-visible location on success. Throws on failure, so the
     * channel handler can report the real reason rather than a bare false —
     * "no space left on device" and "the file is gone" need different answers
     * from the person reading the message.
     */
    fun exportToDownloads(context: Context, sourcePath: String, displayName: String): String {
        val source = File(sourcePath)
        require(source.exists() && source.isFile) { "The downloaded file is no longer on disk" }

        val wanted = displayName.ifBlank { source.name }
        // An HLS download is a playlist and its segments, not a file to copy.
        val hls = if (source.name.endsWith(".m3u8", ignoreCase = true)) HlsFileJoin.plan(source) else null
        val safeName = sanitise(
            if (hls == null) wanted else wanted.substringBeforeLast('.') + hls.extension
        )
        val mime = mimeTypeOf(safeName)
        val write: (OutputStream) -> Unit = { output ->
            if (hls != null) {
                HlsFileJoin.write(hls, output)
            } else {
                source.inputStream().use { it.copyTo(output, DEFAULT_BUFFER_SIZE) }
            }
        }

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            exportViaMediaStore(context, write, safeName, mime)
        } else {
            exportViaLegacyPath(context, write, safeName)
        }
    }

    private fun exportViaMediaStore(
        context: Context,
        write: (OutputStream) -> Unit,
        name: String,
        mime: String
    ): String {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            // Into a Sozo subfolder, so a year of downloads is one folder
            // rather than scattered through everything else the device saved.
            put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Sozo")
            // Hidden from other apps until the copy is complete. Without this a
            // media scanner can index — and a player can open — a file that is
            // still being written, which looks like a corrupt download.
            put(MediaStore.Downloads.IS_PENDING, 1)
        }

        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("Could not create the file in Downloads")

        try {
            resolver.openOutputStream(uri).use { output ->
                requireNotNull(output) { "Could not open Downloads for writing" }
                write(output)
            }
        } catch (e: Exception) {
            // A half-written entry in the user's Downloads is worse than none:
            // it is visible, it is broken, and nothing else will clean it up.
            resolver.delete(uri, null, null)
            throw e
        }

        resolver.update(
            uri,
            ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) },
            null,
            null
        )
        return "Downloads/Sozo/$name"
    }

    private fun exportViaLegacyPath(
        context: Context,
        write: (OutputStream) -> Unit,
        name: String
    ): String {
        // Both checks are here rather than at the call site because each has a
        // different answer for the person reading the message, and the raw
        // failure for both is the same unhelpful EACCES from mkdirs().
        if (Environment.getExternalStorageState() != Environment.MEDIA_MOUNTED) {
            throw IllegalStateException(
                "Shared storage is not available right now — it may be mounted on a computer"
            )
        }
        if (!hasLegacyWritePermission(context)) {
            throw IllegalStateException(
                "Sozo needs storage access to save into Downloads on this version of Android. " +
                    "Grant it under Settings, Apps, Sozo, Permissions, then try again."
            )
        }
        val dir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "Sozo"
        )
        if (!dir.exists() && !dir.mkdirs()) {
            throw IllegalStateException("Could not create the Downloads/Sozo folder")
        }
        val target = uniqueFile(dir, name)
        try {
            target.outputStream().use(write)
        } catch (e: Exception) {
            target.delete()
            throw e
        }
        return "Downloads/Sozo/${target.name}"
    }

    /**
     * Whether writing into `/sdcard/Download` is allowed on this device.
     *
     * Android 5 grants `WRITE_EXTERNAL_STORAGE` at install time, Android 6
     * through 9 only once the user has agreed to it, and Android 10 and above
     * never grant it — which is why the caller only asks on the legacy branch.
     * `ContextCompat` is what makes the first case answer true: the framework
     * check exists only from API 23.
     */
    private fun hasLegacyWritePermission(context: Context): Boolean =
        ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.WRITE_EXTERNAL_STORAGE
        ) == PackageManager.PERMISSION_GRANTED

    /**
     * `name.mkv`, `name (2).mkv`, … — the legacy path overwrites silently
     * otherwise, and two episodes with the same title would leave one file.
     * MediaStore does this itself on Q and above.
     */
    private fun uniqueFile(dir: File, name: String): File {
        val candidate = File(dir, name)
        if (!candidate.exists()) return candidate
        val stem = name.substringBeforeLast('.', name)
        val ext = name.substringAfterLast('.', "")
        var n = 2
        while (true) {
            val next = File(dir, if (ext.isEmpty()) "$stem ($n)" else "$stem ($n).$ext")
            if (!next.exists()) return next
            n++
        }
    }

    /**
     * Strips what a filesystem — or a file manager — will not accept.
     *
     * Episode titles arrive with colons and slashes in them ("S01:E04 — Part
     * 1/2"), and on the legacy path a slash silently turns one file into a
     * directory that does not exist.
     */
    private fun sanitise(name: String): String {
        val cleaned = name
            .replace(Regex("""[\\/:*?"<>|]"""), "-")
            .replace(Regex("""\s+"""), " ")
            .trim()
            .trimEnd('.')
        // Most filesystems cap a name at 255 bytes; leave room for the " (2)"
        // that uniqueFile may add.
        return if (cleaned.length <= 200) cleaned.ifBlank { "sozo-download" }
        else cleaned.take(200)
    }

    private fun mimeTypeOf(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        // Some Android builds map .ts to Qt's translation files.
        if (ext == "ts") return "video/mp2t"
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            // MKV is what most of these downloads actually are, and older
            // Android builds do not map the extension at all — an empty MIME
            // type makes MediaStore reject the insert outright.
            ?: when (ext) {
                "mkv" -> "video/x-matroska"
                "m3u8" -> "application/vnd.apple.mpegurl"
                else -> "application/octet-stream"
            }
    }
}
