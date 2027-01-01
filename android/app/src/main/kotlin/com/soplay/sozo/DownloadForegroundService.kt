package com.soplay.sozo

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.abs
import kotlin.math.min

/**
 * The Android downloader.
 *
 * ## Why a foreground service at all
 *
 * A download that stops the moment somebody leaves the app is not a download.
 * Everything here exists so the transfer outlives the UI — which also means
 * nothing here can ask the UI a question, and every failure has to be recorded
 * somewhere Dart can read it later.
 *
 * ## The rule this file now holds
 *
 * **`completed` is never written unless the artefact is on disk and whole.**
 *
 * The previous version wrote it on the strength of the transfer having
 * returned. A transfer can return from a dozen places without a file behind it
 * — a socket closed clean at 80%, a segment served as an HTML error page, a
 * process killed between the last write and the rename — and every one of them
 * produced a row that said "Downloaded" and a tap that answered "File not
 * found", with no retry offered because the row was not `failed`.
 *
 * Three things hold the rule:
 *
 *  * nothing is written to its final name: `.part` first, rename on success,
 *  * a declared `Content-Length` that is not met is a failure, not a finish,
 *  * a multi-part download writes a manifest and is counted against it before
 *    it is allowed to say it is done.
 *
 * ## Android versions
 *
 * | API | What changes here |
 * |-----|-------------------|
 * | 24  | The floor. `stopForeground(Boolean)` is the only overload. |
 * | 26  | Notification channel required. |
 * | 29  | Foreground service TYPE required in the call, not only the manifest. |
 * | 31  | A service started from the background throws — caught, recorded, not crashed. |
 * | 33  | `POST_NOTIFICATIONS`. Denying it must NOT stop the download. |
 * | 34  | The manifest type and the call's type must agree, and the permission must be declared. |
 * | 35  | `dataSync` services are time-capped; `onTimeout` arrives and must be honoured. |
 */
class DownloadForegroundService : Service() {

    private val notificationManager by lazy {
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Watches the network for the life of the service, not only at start.
     *
     * "Wi-Fi only" used to be read once, in [startTask]. Somebody who queued a
     * season at home and then walked out of the house paid for the rest of it
     * over mobile data while the setting still said Wi-Fi only — the one
     * failure in this file that costs the viewer money rather than patience.
     */
    private val networkWatch = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = holdWifiOnlyTasks()

        override fun onLost(network: Network) = holdWifiOnlyTasks()

        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) =
            holdWifiOnlyTasks()
    }

    private var watchingNetwork = false
    private val mainThread = Handler(Looper.getMainLooper())
    private var lastStartId = 0

    /**
     * One run of a download: true once it is told to stop, with the reason.
     *
     * Kept with the run rather than by download id, because a resume can start
     * the next run before the last one has let go, and by id the last one
     * cleared away what belonged to the next.
     */
    private class Task(val wifiOnly: Boolean) : AtomicBoolean(false) {
        @Volatile
        var reason: String? = null
            private set

        /** Down once the run touches neither files nor state any more. */
        val finished = CountDownLatch(1)

        fun stop(why: String) {
            reason = why
            set(true)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        watchNetwork()
    }

    override fun onDestroy() {
        if (watchingNetwork) {
            watchingNetwork = false
            runCatching {
                connectivity()?.unregisterNetworkCallback(networkWatch)
            }
        }
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        when (intent?.action) {
            ACTION_START -> if (!startTask(intent)) stopWhenIdle()
            ACTION_CANCEL -> stopTask(intent.getStringExtra(EXTRA_ID).orEmpty(), STOP_CANCEL)
            ACTION_PAUSE -> stopTask(intent.getStringExtra(EXTRA_ID).orEmpty(), STOP_PAUSE)
            ACTION_CANCEL_ALL -> activeTasks.values.forEach { it.stop(STOP_CANCEL) }
        }
        if (intent?.action != ACTION_START && activeTasks.isEmpty()) stopWhenIdle()
        // START_NOT_STICKY, not START_STICKY. A restart with a null intent used
        // to bring the service back with nothing to do, so it sat in the
        // foreground holding a notification for a download that no longer
        // existed. Dart restarts what was interrupted at launch, which is the
        // one place that knows what "interrupted" means.
        return START_NOT_STICKY
    }

    /**
     * Android 15 caps how long a `dataSync` service may run.
     *
     * The cap is real and the download does not get to argue with it. What it
     * gets to do is stop cleanly: the partial file stays, the row says paused
     * rather than failed, and the next launch resumes from the bytes already
     * written. Ignoring this means the system kills the process and the row is
     * left claiming to be downloading forever.
     *
     * Stopped as [STOP_SYSTEM], not as a pause: nothing ever resumes a pause,
     * because a pause is a decision the viewer made. This one they did not.
     */
    override fun onTimeout(startId: Int, fgsType: Int) {
        activeTasks.keys.forEach { id -> stopTask(id, STOP_SYSTEM) }
        stopForegroundCompat()
        stopSelf()
    }

    /**
     * Leaves the foreground once nothing is running. Main thread only: starts
     * arrive there too, so one cannot slip in between the look and the stop. One
     * that is on its way has a newer id than [lastStartId], and keeps the
     * service.
     */
    private fun stopWhenIdle() {
        if (activeTasks.isEmpty()) {
            stopForegroundCompat()
            stopSelf(lastStartId)
        } else {
            notificationManager.notify(
                SUMMARY_NOTIFICATION_ID,
                buildSummaryNotification("${activeTasks.size} downloads running")
            )
        }
    }

    /**
     * False when nothing came of it. Every start enters the foreground first,
     * those too: one asked for with startForegroundService that never gets
     * there takes the app down.
     */
    private fun startTask(intent: Intent): Boolean {
        val title = intent.getStringExtra(EXTRA_TITLE).takeUnless { it.isNullOrBlank() }
            ?: getString(R.string.download_running)
        val inForeground = enterForeground(title)
        val id = intent.getStringExtra(EXTRA_ID).orEmpty()
        val artefactPath = intent.getStringExtra(EXTRA_LOCAL_PATH).orEmpty()
        val kind = intent.getStringExtra(EXTRA_KIND).takeUnless { it.isNullOrBlank() } ?: KIND_VIDEO
        val url = intent.getStringExtra(EXTRA_URL).orEmpty()
        val pageUrls = parseStringArray(intent.getStringExtra(EXTRA_PAGE_URLS_JSON).orEmpty())
        val imageHeaders = runCatching {
            val entries = JSONArray(intent.getStringExtra(EXTRA_IMAGE_HEADERS_JSON) ?: "[]")
            (0 until entries.length()).map { parseHeaders(entries.optJSONObject(it)?.toString() ?: "{}") }
        }.getOrDefault(emptyList())
        val wifiOnly = intent.getBooleanExtra(EXTRA_WIFI_ONLY, false)
        val videoHeight = intent.getIntExtra(EXTRA_VIDEO_HEIGHT, 0)
        val segmentRelay = intent.getStringExtra(EXTRA_SEGMENT_RELAY)

        if (id.isEmpty() || artefactPath.isEmpty()) return false
        if (kind == KIND_MANGA) {
            if (pageUrls.isEmpty()) return false
        } else if (url.isEmpty()) {
            return false
        }
        // A task that has already been told to stop is not a reason to refuse the
        // next start. It is replaced at once, here, so that a pause or a cancel
        // arriving next reaches the new one; the new one's worker waits for it.
        if (activeTasks[id]?.get() == false) return false

        val headers = parseHeaders(intent.getStringExtra(EXTRA_HEADERS_JSON).orEmpty())

        // Checked here as well as in Dart. The service outlives the app, so a
        // queue that left Wi-Fi after starting would keep spending mobile data
        // with nothing on screen able to stop it. [networkWatch] keeps checking
        // for as long as the transfer runs; this is only the first check.
        if (wifiOnly && !isOnAllowedNetwork()) {
            activeTasks.remove(id)
            updateState(
                id, title, url, artefactPath, STATUS_PAUSED, 0, 0, 0,
                WAITING_FOR_WIFI
            )
            return false
        }

        val token = Task(wifiOnly)
        // `pending` until a worker actually picks it up. The pool holds two, so
        // marking everything `downloading` at submit time made a queue of
        // twenty look like twenty running transfers — and made pausing one of
        // them look like it had done nothing.
        val previous = synchronized(stateLock) {
            activeTasks.put(id, token).also {
                updateState(id, title, url, artefactPath, STATUS_PENDING, 0, 0, 0, null)
            }
        }

        if (!inForeground) {
            // Android 12+ refuses a foreground service started from the
            // background. Recorded rather than crashed: the row can then say
            // so, and the next launch — with the app in front — starts it.
            activeTasks.remove(id, token)
            updateState(
                id, title, url, artefactPath, STATUS_FAILED, 0, 0, 0,
                "the system would not allow a background download to start"
            )
            return false
        }

        executor.execute {
            try {
                // Both write the same files. Bounded, because the other may be
                // stuck on a read; it looks at its token before it writes again.
                previous?.finished?.await(TASK_CLEAR_TIMEOUT_MS, TimeUnit.MILLISECONDS)
                if (token.get()) {
                    finishStopped(id, title, url, artefactPath, token)
                    return@execute
                }
                updateState(id, title, url, artefactPath, STATUS_DOWNLOADING, 0, 0, 0, null, token)
                val result = when (kind) {
                    KIND_MANGA -> downloadPages(id, title, artefactPath, pageUrls, headers, imageHeaders, token)
                    KIND_HLS -> downloadHls(id, title, url, artefactPath, headers, token, videoHeight, segmentRelay)
                    else -> downloadFile(id, title, url, artefactPath, headers, token)
                }
                when {
                    token.get() -> finishStopped(id, title, url, artefactPath, token)
                    else -> finishCompleted(id, title, url, artefactPath, kind, result, token)
                }
            } catch (e: Exception) {
                if (token.get()) {
                    finishStopped(id, title, url, artefactPath, token)
                } else if (updateState(
                        id, title, url, artefactPath, STATUS_FAILED, 0, 0, 0,
                        e.message ?: e.javaClass.simpleName, token
                    )
                ) {
                    notificationManager.cancel(notificationId(id))
                }
            } finally {
                activeTasks.remove(id, token)
                token.finished.countDown()
                mainThread.post { stopWhenIdle() }
            }
        }
        return true
    }

    /** What a transfer produced, before anything is allowed to call it done. */
    private data class Transferred(
        val completedUnits: Long,
        val totalUnits: Long,
        val sizeBytes: Long
    )

    // --- one file ------------------------------------------------------------

    private fun downloadFile(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        headers: Map<String, String>,
        token: Task
    ): Transferred {
        val target = File(artefactPath)
        target.parentFile?.mkdirs()
        val part = File("$artefactPath.part")

        var written = 0L
        var total = 0L
        // A dropped connection used to fail the file outright, and the retry
        // waited out the queue's backoff before a new request resumed it. It
        // resumes here, at once, from the bytes already on disk.
        var round = 0
        var inPieces = true
        while (true) {
            try {
                val got = downloadFileOnce(id, title, url, artefactPath, part, headers, token, total, inPieces)
                written = got.first
                total = got.second
                if (token.get()) return Transferred(written, total, written)
                if (total > 0L && written < total && round < FILE_RESUMES) {
                    round++
                    continue
                }
                break
            } catch (e: PieceRefused) {
                inPieces = false
            } catch (e: IOException) {
                if (token.get() || !isResumable(e) || round >= FILE_RESUMES) throw e
                round++
                try {
                    Thread.sleep(800L * round)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    throw e
                }
            }
        }

        if (written <= 0L) throw IOException("nothing was written")
        // The server said how long it was and we have less. The connection
        // closed clean, which from inside the read loop is indistinguishable
        // from success — and this is the check that tells them apart.
        if (total > 0L && written < total) {
            throw IOException("incomplete: $written of $total bytes")
        }

        target.delete()
        if (!part.renameTo(target)) throw IOException("could not finish the file")
        FilePieces.clear(part)
        return Transferred(written, written, written)
    }

    /** One request for the rest of [part]; returns what is on disk and the size. */
    private fun downloadFileOnce(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        part: File,
        headers: Map<String, String>,
        token: Task,
        knownTotal: Long,
        inPieces: Boolean
    ): Pair<Long, Long> {
        // Resume from the partial, never from the finished name: a file at the
        // final name is a download that already succeeded.
        var written = if (part.exists()) part.length() else 0L
        if (knownTotal > 0L && written >= knownTotal) return written to knownTotal
        val connection = openConnection(url, headers, written)
        val code = connection.responseCode
        rejectFailedResponse(code, connection)
        // Checked before the partial is touched: a web page now must not cost
        // the bytes an earlier attempt already saved.
        val body = mediaStream(connection)
        // Stopped while the server was thinking: the file may be another's now.
        if (token.get()) {
            body.close()
            return written to knownTotal
        }

        val append = written > 0 && code == HttpURLConnection.HTTP_PARTIAL
        if (!append) {
            part.delete()
            written = 0L
        }

        val declared = connection.getHeaderFieldLong("Content-Length", -1L)
        val total = if (declared > 0) written + declared else knownTotal
        updateState(id, title, url, artefactPath, STATUS_DOWNLOADING, written, total, written, null, token)
        updateProgressNotification(id, title, written, total)

        val ranges = code == HttpURLConnection.HTTP_PARTIAL ||
            connection.getHeaderField("Accept-Ranges").orEmpty().contains("bytes", ignoreCase = true)
        if (inPieces && ranges && total - written >= FilePieces.PIECE * 2) {
            val told = AtomicLong()
            FilePieces(part, total) { from, until -> openPiece(url, headers, from, until, total) }
                .fetch(body, FILE_WORKERS, { token.get() }) { have ->
                    val now = System.currentTimeMillis()
                    val last = told.get()
                    if (now - last >= 250 && told.compareAndSet(last, now)) {
                        reportProgress(id, title, url, artefactPath, have, total, have, token)
                    }
                }
            return part.length() to total
        }

        body.use { input ->
            FileOutputStream(part, append).use { output ->
                val buffer = ByteArray(IO_BUFFER)
                while (true) {
                    val read = input.read(buffer)
                    // After the read, which is where a stop finds it waiting:
                    // what it brings is not added to a file started again.
                    if (read == -1 || token.get()) break
                    output.write(buffer, 0, read)
                    written += read
                    reportProgress(id, title, url, artefactPath, written, total, written, token)
                }
                output.flush()
            }
        }
        return written to total
    }

    /** Exactly [from] until [until] of a file that is [total] long. */
    private fun openPiece(url: String, headers: Map<String, String>, from: Long, until: Long, total: Long): InputStream {
        val connection = openConnection(url, headers, 0L, HlsDownloadPlaylist.ByteRange(from, until - from))
        val code = connection.responseCode
        val range = connection.getHeaderField("Content-Range").orEmpty()
        if (code == HttpURLConnection.HTTP_PARTIAL && range.startsWith("bytes $from-") && range.endsWith("/$total")) {
            return connection.inputStream
        }
        connection.disconnect()
        throw PieceRefused("HTTP $code for a piece ($range)", passing = code == 429 || code == 503)
    }

    /**
     * A failure the bytes on disk can recover from: the connection, not the
     * answer. A refused link or a page that is not media fails the same way
     * every time, and asking again only spends the viewer's data.
     */
    private fun isResumable(e: IOException): Boolean {
        val message = e.message.orEmpty()
        if (message.startsWith("HTTP ") || message.startsWith(NOT_MEDIA)) return false
        return e !is java.io.FileNotFoundException
    }

    // --- playlist ------------------------------------------------------------

    private fun downloadHls(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        headers: Map<String, String>,
        token: Task,
        videoHeight: Int,
        segmentRelay: String?
    ): Transferred {
        val target = File(artefactPath)
        val folder = target.parentFile ?: throw IOException("no folder for the playlist")
        folder.mkdirs()

        var playlistUrl = url
        var playlist = readText(url, headers)
        var master: String? = null
        var audio: HlsDownloadPlaylist.AudioRendition? = null
        if (playlist.contains("#EXT-X-STREAM-INF")) {
            playlistUrl = HlsDownloadPlaylist.pickVariantUrl(playlist, HlsDownloadPlaylist.baseUrlOf(url), videoHeight)
                ?: throw IOException("no variant in the master playlist")
            master = playlist
            audio = HlsDownloadPlaylist.audioRendition(playlist, HlsDownloadPlaylist.baseUrlOf(url), playlistUrl)
            playlist = readText(playlistUrl, headers)
        }

        val video = HlsPart(
            playlist, playlistUrl,
            HlsDownloadPlaylist.parseSegments(playlist, HlsDownloadPlaylist.baseUrlOf(playlistUrl)),
            segmentName = { "seg_$it.ts" },
            keyName = { "key_$it.bin" },
            mapName = { i, ext -> "init_$i$ext" }
        )
        if (video.segments.isEmpty()) throw IOException("no segments in the playlist")

        // Audio that is a rendition of its own. The variant's playlist then
        // carries pictures only, and saving just that made a silent episode
        // that finished, verified and played without a sound.
        var sound: HlsPart? = null
        if (audio != null) {
            val text = readText(audio.url, headers)
            val segments = HlsDownloadPlaylist.parseSegments(text, HlsDownloadPlaylist.baseUrlOf(audio.url))
            if (segments.isNotEmpty()) {
                sound = HlsPart(
                    text, audio.url, segments,
                    segmentName = { "aud_$it.ts" },
                    keyName = { "aud_key_$it.bin" },
                    mapName = { i, ext -> "aud_init_$i$ext" }
                )
            }
        }
        val parts = listOfNotNull(video, sound)

        // Keys and init segments, fetched and pointed at locally. They used to
        // stay as CDN urls (or urls relative to a folder that does not exist on
        // the phone), so an AES-128 episode could not be decrypted offline and
        // an fMP4 one had no header to start from. Names match the Dart
        // downloader's, so either can read the other's folder.
        for (part in parts) {
            val aux = HlsDownloadPlaylist.auxiliaryEntries(part.playlist)
            for (i in aux.indices) {
                if (token.get()) return Transferred(0, video.segments.size.toLong(), 0)
                val entry = aux[i]
                val resolved = HlsDownloadPlaylist.resolveUrl(entry.uri, HlsDownloadPlaylist.baseUrlOf(part.url))
                // A data: key is already inline; skd:// is FairPlay. Both stay.
                if (!resolved.startsWith("http://") && !resolved.startsWith("https://")) continue
                val name = if (entry.isMap) {
                    part.mapName(i, HlsDownloadPlaylist.mapExtensionOf(resolved))
                } else {
                    part.keyName(i)
                }
                val file = File(folder, name)
                if (!file.exists() || file.length() == 0L) {
                    // A key is sixteen raw bytes that servers label as anything,
                    // text/plain included; the media check would refuse a good one.
                    fetchPart(resolved, file, headers, token, entry.range, checkMedia = false)
                }
                part.auxNames[entry.key] = name
            }
        }

        // Several at a time, video and audio in one queue. One by one left the
        // connection idle between round trips, and a 24-minute episode took
        // about as long to save as to watch.
        val jobs = parts.flatMap { part -> part.segments.indices.map { part to it } }
        val total = jobs.size.toLong()
        val done = AtomicInteger(0)
        val bytes = AtomicLong(0L)
        inParallel(jobs.size, SEGMENT_WORKERS, token) { j ->
            val (part, i) = jobs[j]
            val segment = File(folder, part.segmentName(i))
            // A zero-length or missing segment is re-fetched. The old code
            // trusted any file that existed, so a segment truncated by a killed
            // process was never fetched again and the episode played to that
            // point and stopped.
            if (!segment.exists() || segment.length() == 0L) {
                val original = part.segments[i].url
                val relayed = MediaSegmentRelay.rewrite(original, segmentRelay)
                fetchPart(relayed ?: original, segment, if (relayed == null) headers else emptyMap(), token, part.segments[i].range)
            }
            if (token.get()) return@inParallel
            val size = bytes.addAndGet(segment.length())
            val count = done.incrementAndGet().toLong()
            reportProgress(id, title, url, artefactPath, count, total, size, token)
        }
        if (token.get()) return Transferred(done.get().toLong(), total, bytes.get())

        // The manifest first, the playlists next, the index last. The index is
        // what the verifier treats as "this download exists", so a crash in
        // between leaves something that still reads as incomplete.
        writeManifest(folder, KIND_HLS, video.segments.size, bytes.get(), sound?.segments?.size)
        val soundPart = sound
        if (soundPart == null || master == null || audio == null) {
            target.writeText(HlsDownloadPlaylist.buildLocalPlaylist(playlist, video.auxNames))
        } else {
            File(folder, HlsDownloadPlaylist.VIDEO_PLAYLIST)
                .writeText(HlsDownloadPlaylist.buildLocalPlaylist(video.playlist, video.auxNames))
            File(folder, HlsDownloadPlaylist.AUDIO_PLAYLIST).writeText(
                HlsDownloadPlaylist.buildLocalPlaylist(soundPart.playlist, soundPart.auxNames, soundPart.segmentName)
            )
            target.writeText(HlsDownloadPlaylist.localMaster(master, audio.mediaTag, audio.streamTag))
        }
        return Transferred(total, total, bytes.get())
    }

    /** One media playlist of a download, and the names its files take on disk. */
    private class HlsPart(
        val playlist: String,
        val url: String,
        val segments: List<HlsDownloadPlaylist.Segment>,
        val segmentName: (Int) -> String,
        val keyName: (Int) -> String,
        val mapName: (Int, String) -> String
    ) {
        val auxNames = HashMap<String, String>()
    }

    /**
     * Runs [task] for each index below [count], [workers] at a time, on
     * threads of their own. The first failure stops new work being handed out
     * and is rethrown once the parts in flight are done; a stop does the same
     * quietly.
     */
    private fun inParallel(
        count: Int,
        workers: Int,
        token: Task,
        task: (Int) -> Unit
    ) {
        if (count <= 0) return
        val threads = min(workers, count)
        val next = AtomicInteger(0)
        val error = AtomicReference<Throwable?>(null)
        val pool = Executors.newFixedThreadPool(threads)
        try {
            repeat(threads) {
                pool.execute {
                    while (error.get() == null && !token.get()) {
                        val i = next.getAndIncrement()
                        if (i >= count) break
                        try {
                            task(i)
                        } catch (t: Throwable) {
                            error.compareAndSet(null, t)
                            break
                        }
                    }
                }
            }
        } finally {
            pool.shutdown()
        }
        try {
            pool.awaitTermination(Long.MAX_VALUE, TimeUnit.MILLISECONDS)
        } catch (e: InterruptedException) {
            pool.shutdownNow()
            Thread.currentThread().interrupt()
            throw IOException("interrupted")
        }
        error.get()?.let { throw it }
    }

    // --- pages ---------------------------------------------------------------

    private fun downloadPages(
        id: String,
        title: String,
        folderPath: String,
        pageUrls: List<String>,
        headers: Map<String, String>,
        imageHeaders: List<Map<String, String>>,
        token: Task
    ): Transferred {
        val folder = File(folderPath)
        folder.mkdirs()
        if (pageUrls.isEmpty()) throw IOException("the chapter has no pages")

        val done = AtomicInteger(0)
        val bytes = AtomicLong(0L)
        inParallel(pageUrls.size, PAGE_WORKERS, token) { i ->
            val page = File(folder, "p_${i.toString().padStart(3, '0')}${imageExtensionFrom(pageUrls[i])}")
            if (!page.exists() || page.length() == 0L) {
                val perImage = imageHeaders.getOrNull(i).orEmpty()
                // HTTP header names are case-insensitive; the page's override wins.
                val requestHeaders = headers.filterKeys { key ->
                    perImage.keys.none { it.equals(key, ignoreCase = true) }
                } + perImage
                fetchPart(pageUrls[i], page, requestHeaders, token)
            }
            if (token.get()) return@inParallel
            val size = bytes.addAndGet(page.length())
            val count = done.incrementAndGet().toLong()
            reportProgress(id, title, "", folderPath, count, pageUrls.size.toLong(), size, token)
        }
        if (token.get()) return Transferred(done.get().toLong(), pageUrls.size.toLong(), bytes.get())

        writeManifest(folder, KIND_MANGA, pageUrls.size, bytes.get())
        return Transferred(pageUrls.size.toLong(), pageUrls.size.toLong(), bytes.get())
    }

    // --- finishing -----------------------------------------------------------

    /**
     * Writes `completed` — and only after checking there is something to open.
     *
     * This is the whole point of the rewrite. A completion that cannot be
     * opened is worse than a failure: a failure offers a retry, and a lying
     * completion offers a viewer on a plane a toast saying "File not found".
     */
    private fun finishCompleted(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        kind: String,
        result: Transferred,
        token: Task
    ) {
        val artefact = File(artefactPath)
        val whole = when (kind) {
            KIND_MANGA -> artefact.isDirectory && countParts(artefact, "p_") > 0
            else -> artefact.isFile && artefact.length() > 0L
        }
        if (!whole) {
            updateState(
                id, title, url, artefactPath, STATUS_FAILED, 0, 0, 0,
                "the download finished with nothing on disk", token
            )
            notificationManager.cancel(notificationId(id))
            return
        }
        val size = if (result.sizeBytes > 0) result.sizeBytes else sizeOf(artefact)
        val written = updateState(
            id, title, url, artefactPath, STATUS_COMPLETED,
            result.completedUnits, result.totalUnits, size, null, token
        )
        if (!written) return
        notificationManager.notify(
            notificationId(id),
            buildDoneNotification(title, getString(R.string.download_done))
        )
    }

    /**
     * The terminal state for a download stopped on purpose.
     *
     * A pause keeps what is on disk and reports it, so the list can say
     * "paused at 42%" rather than resetting to zero — which is what the
     * cancel-only path did, and which made a pause indistinguishable from
     * starting over.
     *
     * A stop the service decided on itself — the phone left Wi-Fi, or Android
     * 15's time cap expired — keeps the bytes the same way, but says so in the
     * `error` field. Dart restarts those and leaves a real pause alone: without
     * the distinction every forced stop looked like the viewer's own decision,
     * which nothing ever resumes, so on a hotspot or a flaky line a download
     * was parked for good within a second of starting.
     */
    private fun finishStopped(id: String, title: String, url: String, artefactPath: String, token: Task) {
        val reason = token.reason
        if (reason != STOP_PAUSE && reason != STOP_NETWORK && reason != STOP_SYSTEM) {
            if (updateState(id, title, url, artefactPath, STATUS_CANCELLED, 0, 0, 0, null, token)) {
                notificationManager.cancel(notificationId(id))
            }
            return
        }
        val held = when (reason) {
            STOP_NETWORK -> WAITING_FOR_WIFI
            STOP_SYSTEM -> STOPPED_BY_SYSTEM
            else -> null
        }

        val state = JSONObject(readStates(this)).optJSONObject(id)
        val part = File("$artefactPath.part")
        val artefact = File(artefactPath)
        val total = state?.optLong(KEY_TOTAL, 0L) ?: 0L
        // One file: trust the file over the counter — the process can die
        // between a write and its record, and the bytes on disk are the bytes
        // the next Range request must skip. A folder (segments, pages): the
        // counter is in parts, and the size is what the folder holds; it used
        // to report the part count as bytes.
        val (completed, size) = when {
            part.exists() -> part.length().let { it to it }
            artefact.isFile && !artefactPath.endsWith(".m3u8") -> artefact.length().let { it to it }
            else -> {
                val folder = if (artefact.isDirectory) artefact else artefact.parentFile
                (state?.optLong(KEY_COMPLETED, 0L) ?: 0L) to (folder?.let { sizeOf(it) } ?: 0L)
            }
        }
        if (updateState(id, title, url, artefactPath, STATUS_PAUSED, completed, total, size, held, token)) {
            notificationManager.notify(notificationId(id), buildPausedNotification(id, title, completed, total))
        }
    }

    // --- http ----------------------------------------------------------------

    /** One part, with a short backoff so a blip does not cost the episode. */
    private fun fetchPart(
        url: String,
        file: File,
        headers: Map<String, String>,
        token: Task,
        range: HlsDownloadPlaylist.ByteRange? = null,
        checkMedia: Boolean = true
    ) {
        val part = File("${file.path}.part")
        var lastError: Exception? = null
        for (attempt in 0 until PART_ATTEMPTS) {
            if (token.get()) return
            try {
                file.parentFile?.mkdirs()
                val connection = openConnection(url, headers, 0L, range)
                val code = connection.responseCode
                rejectFailedResponse(code, connection)
                // A server that ignores Range sends the whole file; the slice
                // is cut out of it rather than every segment being saved as a
                // full copy of the one file they all live in.
                var skip = if (range != null && code != HttpURLConnection.HTTP_PARTIAL) range.offset else 0L
                val want = range?.length ?: -1L
                var written = 0L
                mediaStream(connection, checkMedia).use { input ->
                    if (token.get()) return
                    FileOutputStream(part, false).use { output ->
                        val buffer = ByteArray(IO_BUFFER)
                        while (true) {
                            val read = input.read(buffer)
                            if (token.get()) return
                            if (read == -1) break
                            var from = 0
                            var n = read
                            if (skip > 0) {
                                if (n <= skip) {
                                    skip -= n
                                    continue
                                }
                                from = skip.toInt()
                                n -= from
                                skip = 0
                            }
                            if (want >= 0 && n > want - written) n = (want - written).toInt()
                            output.write(buffer, from, n)
                            written += n
                            if (want >= 0 && written >= want) break
                        }
                        output.flush()
                    }
                }
                if (part.length() <= 0L) throw IOException("empty part")
                file.delete()
                if (!part.renameTo(file)) throw IOException("could not finish a part")
                return
            } catch (e: Exception) {
                if (token.get()) return
                part.delete()
                // A web page is the same web page on the next attempt, and
                // asking twice more only spends the viewer's data and time.
                if (isNotMedia(e)) throw e
                lastError = e
                // 400ms, 800ms, 1600ms.
                try {
                    Thread.sleep(400L shl attempt)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    return
                }
            }
        }
        throw lastError ?: IOException("could not fetch $url")
    }

    /**
     * A playlist. One that is a web page fails as one, the way the Dart
     * downloader's does, instead of as "no segments in the playlist".
     */
    private fun readText(url: String, headers: Map<String, String>): String {
        val connection = openConnection(url, headers, 0L)
        rejectFailedResponse(connection.responseCode, connection)
        return mediaStream(connection).bufferedReader().use { it.readText() }
    }

    private fun openConnection(
        url: String,
        headers: Map<String, String>,
        rangeStart: Long,
        slice: HlsDownloadPlaylist.ByteRange? = null
    ): HttpURLConnection {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.connectTimeout = 20_000
        connection.readTimeout = 30_000
        connection.instanceFollowRedirects = true
        headers.forEach { (key, value) ->
            if (key.isNotBlank() && value.isNotBlank()) {
                connection.setRequestProperty(key, value)
            }
        }
        if (slice != null) {
            connection.setRequestProperty("Range", "bytes=${slice.offset}-${slice.offset + slice.length - 1}")
        } else if (rangeStart > 0L) {
            connection.setRequestProperty("Range", "bytes=$rangeStart-")
        }
        return connection
    }

    /**
     * A status the caller can act on.
     *
     * `HttpURLConnection` throws `FileNotFoundException` for a 404 and nothing
     * at all for a 403 with a body — so an unchecked 403 used to be saved as
     * the video. Naming the code is what lets Dart tell "the link expired" from
     * "the connection dropped".
     */
    private fun rejectFailedResponse(code: Int, connection: HttpURLConnection) {
        if (code in 200..299) return
        connection.disconnect()
        throw IOException("HTTP $code")
    }

    /**
     * The body of [connection], refused if it is a web page.
     *
     * A challenge page or an error page served as 200 used to be written to
     * `video.mp4`: the download completed, the row said "Downloaded", and the
     * player failed on a file that was HTML.
     *
     * Decided by the first bytes, not the Content-Type. That header was the
     * test, and the HLS CDNs behind vidapi and anikoto label real MPEG-TS
     * segments `text/html`, so every one of their episodes failed on its first
     * disguised segment while the same stream played (see
     * [HlsDownloadPlaylist.looksLikeWebPage]).
     */
    private fun mediaStream(connection: HttpURLConnection, checkMedia: Boolean = true): InputStream {
        val input = BufferedInputStream(connection.inputStream, IO_BUFFER)
        if (!checkMedia) return input
        val head = ByteArray(SNIFF_BYTES)
        input.mark(SNIFF_BYTES)
        var n = 0
        try {
            while (n < SNIFF_BYTES) {
                val read = input.read(head, n, SNIFF_BYTES - n)
                if (read == -1) break
                n += read
            }
            input.reset()
        } catch (e: IOException) {
            input.close()
            throw e
        }
        if (HlsDownloadPlaylist.looksLikeWebPage(head, n)) {
            val type = connection.contentType ?: "no type"
            input.close()
            connection.disconnect()
            throw IOException("$NOT_MEDIA: the server answered with a web page ($type)")
        }
        return input
    }

    /** A refusal [mediaStream] made, which no retry can change. */
    private fun isNotMedia(e: Exception): Boolean =
        e is IOException && e.message.orEmpty().startsWith(NOT_MEDIA)

    /**
     * Whether a "Wi-Fi only" transfer may run on the network there is now.
     *
     * The test is the transport, not the metered flag, and it has to be: Dart
     * decides with `connectivity_plus`, which reports transports and knows
     * nothing about metering. Refusing metered networks here made the two
     * layers disagree — on a phone tethered to a hotspot Android marks as
     * metered, Dart kept starting the download and the service kept stopping it
     * within the second, so Resume did nothing but repeat the cycle. The
     * setting means "not mobile data", which is what this now answers.
     */
    private fun isOnAllowedNetwork(): Boolean {
        return try {
            val capabilities = connectivity()?.let { it.getNetworkCapabilities(it.activeNetwork) }
                ?: return true
            if (capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                return true
            }
            !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        } catch (_: Exception) {
            // Unknown counts as allowed: a queue that silently never starts is
            // worse than a download somebody did not expect, because nothing on
            // screen explains it.
            true
        }
    }

    /**
     * Stops every Wi-Fi-only transfer once the phone is no longer on a network
     * the viewer agreed to pay for.
     *
     * The bytes already written stay, the row is marked as held rather than
     * paused, and Dart puts it back in the queue — so walking back into Wi-Fi
     * continues the episode instead of asking for it again.
     */
    private fun holdWifiOnlyTasks() {
        val held = activeTasks.values.filter { it.wifiOnly }
        if (held.isEmpty() || isOnAllowedNetwork()) return
        held.forEach { it.stop(STOP_NETWORK) }
    }

    private fun connectivity(): ConnectivityManager? =
        getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private fun watchNetwork() {
        if (watchingNetwork) return
        runCatching {
            connectivity()?.registerDefaultNetworkCallback(networkWatch)
            watchingNetwork = true
        }
    }

    // --- disk ----------------------------------------------------------------

    /**
     * The record a multi-part download leaves so it can be verified later.
     *
     * Without it, "is this whole" cannot be answered after the fact — which is
     * how a half-downloaded episode came back as `completed` on the next
     * launch.
     */
    private fun writeManifest(folder: File, kind: String, parts: Int, bytes: Long, audioParts: Int? = null) {
        val json = JSONObject()
            .put("kind", kind)
            .put("parts", parts)
        if (audioParts != null) json.put("audioParts", audioParts)
        json
            .put("bytes", bytes)
            .put("writtenAt", System.currentTimeMillis())
        File(folder, MANIFEST_NAME).writeText(json.toString())
    }

    private fun countParts(folder: File, prefix: String): Int =
        folder.listFiles()?.count { it.isFile && it.name.startsWith(prefix) && it.length() > 0 } ?: 0

    private fun sizeOf(artefact: File): Long =
        if (artefact.isDirectory) {
            artefact.walkTopDown().filter { it.isFile }.sumOf { it.length() }
        } else {
            artefact.length()
        }

    private fun parseHeaders(raw: String): Map<String, String> {
        if (raw.isBlank()) return emptyMap()
        return try {
            val json = JSONObject(raw)
            json.keys().asSequence().associateWith { json.optString(it) }
        } catch (_: Exception) {
            emptyMap()
        }
    }

    private fun parseStringArray(raw: String): List<String> {
        if (raw.isBlank()) return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { array.optString(it) }.filter { it.isNotBlank() }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun imageExtensionFrom(url: String): String {
        val path = try {
            URI(url).path?.lowercase().orEmpty()
        } catch (_: Exception) {
            url.lowercase()
        }
        return when {
            path.endsWith(".png") -> ".png"
            path.endsWith(".webp") -> ".webp"
            path.endsWith(".gif") -> ".gif"
            else -> ".jpg"
        }
    }

    // --- control -------------------------------------------------------------

    /**
     * Stops a running download, recording WHY.
     *
     * Pause and cancel interrupt the transfer the same way — the loop checks
     * one flag — but they mean opposite things afterwards. A cancelled download
     * is over; a paused one is a partial file the next start continues from.
     */
    private fun stopTask(id: String, reason: String) {
        activeTasks[id]?.stop(reason)
    }

    // --- state ---------------------------------------------------------------

    /**
     * A step forward in a running transfer.
     *
     * Every buffer used to be a full [updateState]: the whole table of
     * downloads parsed from preferences, rebuilt and written back — thousands
     * of times a second on a fast link, on the same thread moving the bytes.
     * The table is kept in memory now and written out at most once a second
     * while bytes are flowing; Dart reads it every two.
     */
    private fun reportProgress(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        completed: Long,
        total: Long,
        sizeBytes: Long,
        token: Task
    ) {
        val written = updateState(
            id, title, url, artefactPath, STATUS_DOWNLOADING,
            completed, total, sizeBytes, null, token, progress = true
        )
        if (written) updateProgressNotification(id, title, completed, total)
    }

    /**
     * Writes the row of [id]. A worker names its own [token], and one whose
     * download has been started again since is not listened to: false.
     */
    private fun updateState(
        id: String,
        title: String,
        url: String,
        artefactPath: String,
        status: String,
        completedUnits: Long,
        totalUnits: Long,
        sizeBytes: Long,
        error: String?,
        token: Task? = null,
        progress: Boolean = false
    ): Boolean {
        synchronized(stateLock) {
            if (token != null && activeTasks[id] !== token) return false
            val json = states(this)
            val item = JSONObject()
                .put("id", id)
                .put("title", title)
                .put("url", url)
                .put("localPath", artefactPath)
                .put("status", status)
                .put(KEY_COMPLETED, completedUnits)
                .put(KEY_TOTAL, totalUnits)
                .put("sizeBytes", sizeBytes)
            if (error != null) item.put("error", error)
            json.put(id, item)
            val now = System.currentTimeMillis()
            if (progress && now - lastPersistedAt < PERSIST_INTERVAL_MS) return true
            lastPersistedAt = now
            prefs(this).edit().putString(PREF_STATES, json.toString()).apply()
            return true
        }
    }

    // --- notifications -------------------------------------------------------

    /**
     * Enters the foreground, or reports that it could not.
     *
     * API 29 wants the type in the CALL as well as the manifest; API 31 refuses
     * the whole thing when the app is in the background; API 34 rejects a call
     * whose type is not declared. `ServiceCompat` handles the first, the catch
     * handles the second, and the manifest handles the third.
     */
    private fun enterForeground(title: String): Boolean = try {
        ServiceCompat.startForeground(
            this,
            SUMMARY_NOTIFICATION_ID,
            buildSummaryNotification(title),
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            } else {
                0
            }
        )
        true
    } catch (e: Exception) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            e is ForegroundServiceStartNotAllowedException
        ) {
            false
        } else {
            // Anything else is worth surfacing as a failed start rather than
            // taking the process down.
            false
        }
    }

    private fun updateProgressNotification(
        id: String,
        title: String,
        completed: Long,
        total: Long
    ) {
        // Throttled: the transfer updates per buffer, and the shade cannot
        // usefully redraw a thousand times a second — it just costs binder
        // traffic on the same thread the download runs on.
        val now = System.currentTimeMillis()
        val last = lastNotifiedAt[id] ?: 0L
        if (now - last < NOTIFY_INTERVAL_MS) return
        lastNotifiedAt[id] = now
        notificationManager.notify(
            SUMMARY_NOTIFICATION_ID,
            buildProgressNotification(id, title, completed, total)
        )
    }

    private fun buildSummaryNotification(text: String): Notification =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(getString(R.string.downloads_title))
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent())
            .build()

    private fun buildProgressNotification(
        id: String,
        title: String,
        completed: Long,
        total: Long
    ): Notification {
        val percent = if (total > 0L) ((completed * 100L) / total).toInt().coerceIn(0, 100) else 0
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(
                if (total > 0L) "$percent%" else getString(R.string.download_running)
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, percent, total <= 0L)
            .setContentIntent(openAppIntent())
            // Pausing from the shade rather than only from the app: the shade
            // is where somebody is when they notice a download eating their
            // data on the train.
            .addAction(
                android.R.drawable.ic_media_pause,
                getString(R.string.download_pause),
                controlIntent(ACTION_PAUSE, id)
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                getString(R.string.download_cancel),
                controlIntent(ACTION_CANCEL, id)
            )
            .build()
    }

    private fun buildPausedNotification(
        id: String,
        title: String,
        completed: Long,
        total: Long
    ): Notification {
        val percent = if (total > 0L) ((completed * 100L) / total).toInt().coerceIn(0, 100) else 0
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(
                if (total > 0L) {
                    getString(R.string.download_paused_at, percent)
                } else {
                    getString(R.string.download_paused)
                }
            )
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setProgress(100, percent, false)
            .setOngoing(false)
            .setContentIntent(openAppIntent())
            .build()
    }

    private fun buildDoneNotification(title: String, text: String): Notification =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(text)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setContentIntent(openAppIntent())
            .build()

    private fun controlIntent(action: String, id: String): PendingIntent {
        val intent = Intent(this, DownloadForegroundService::class.java)
            .setAction(action)
            .putExtra(EXTRA_ID, id)
        return PendingIntent.getService(
            this,
            // Distinct per action AND per download, or the second one would
            // reuse the first's extras and pause the wrong episode.
            abs((action + id).hashCode() % 1_000_000),
            intent,
            pendingIntentFlags()
        )
    }

    private fun openAppIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(this, 0, intent, pendingIntentFlags())
    }

    private fun pendingIntentFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.downloads_channel),
            NotificationManager.IMPORTANCE_LOW
        )
        notificationManager.createNotificationChannel(channel)
    }

    private fun stopForegroundCompat() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        // Each download has a notification of its own for how it ended. This one
        // may have been posted again since the service left the foreground.
        notificationManager.cancel(SUMMARY_NOTIFICATION_ID)
    }

    companion object {
        const val ACTION_START = "com.soplay.sozo.download.START"
        const val ACTION_CANCEL = "com.soplay.sozo.download.CANCEL"
        const val ACTION_PAUSE = "com.soplay.sozo.download.PAUSE"
        const val ACTION_CANCEL_ALL = "com.soplay.sozo.download.CANCEL_ALL"

        // Why a task was stopped. All four trip the same flag inside the
        // transfer loop; only what happens afterwards differs, and the
        // difference is the whole point — a pause is the viewer's decision and
        // waits for them, the other two are the service's own and come back on
        // their own.
        private const val STOP_CANCEL = "cancel"
        private const val STOP_PAUSE = "pause"
        private const val STOP_NETWORK = "network"
        private const val STOP_SYSTEM = "system"

        /**
         * What a held row carries in `error`, read by Dart's `_syncNative` to
         * tell a stop it must undo from a pause it must respect. Both sides
         * have to spell these the same way.
         */
        const val WAITING_FOR_WIFI = "waiting for Wi-Fi"
        const val STOPPED_BY_SYSTEM = "stopped by the system"

        const val EXTRA_ID = "id"
        const val EXTRA_TITLE = "title"
        const val EXTRA_URL = "url"
        const val EXTRA_LOCAL_PATH = "local_path"
        const val EXTRA_SEGMENT_RELAY = "segment_relay"
        const val EXTRA_HEADERS_JSON = "headers_json"
        const val EXTRA_KIND = "kind"
        const val EXTRA_PAGE_URLS_JSON = "page_urls_json"
        const val EXTRA_IMAGE_HEADERS_JSON = "image_headers_json"
        const val EXTRA_WIFI_ONLY = "wifi_only"
        const val EXTRA_VIDEO_HEIGHT = "video_height"

        // Kinds, matching DownloadKind on the Dart side byte for byte.
        const val KIND_VIDEO = "video"
        const val KIND_HLS = "hls"
        const val KIND_MANGA = "manga"

        private const val STATUS_PENDING = "pending"
        private const val STATUS_DOWNLOADING = "downloading"
        private const val STATUS_PAUSED = "paused"
        private const val STATUS_COMPLETED = "completed"
        private const val STATUS_FAILED = "failed"
        private const val STATUS_CANCELLED = "cancelled"

        private const val KEY_COMPLETED = "completedUnits"
        private const val KEY_TOTAL = "totalUnits"

        const val MANIFEST_NAME = "manifest.json"

        private const val MAX_CONCURRENT = 2
        private const val SEGMENT_WORKERS = 4
        private const val FILE_WORKERS = 4
        private const val PAGE_WORKERS = 3
        private const val FILE_RESUMES = 3
        private const val PERSIST_INTERVAL_MS = 1_000L

        /** 64 KB reads: 8 KB meant eight times the syscalls for the same bytes. */
        private const val IO_BUFFER = 64 * 1024

        /**
         * What [mediaStream] reads ahead to tell a web page from media. Markup
         * needs sixteen; the rest is room for a BOM and leading blank lines.
         */
        private const val SNIFF_BYTES = 512

        /** The prefix Dart's `DownloadFailureKind.classify` reads as notMedia. */
        private const val NOT_MEDIA = "not media"

        private const val TASK_CLEAR_TIMEOUT_MS = 4_000L
        private const val PART_ATTEMPTS = 3
        private const val NOTIFY_INTERVAL_MS = 500L

        private const val CHANNEL_ID = "soplay_downloads"
        private const val SUMMARY_NOTIFICATION_ID = 2100
        private const val PREF_NAME = "soplay_downloads"
        private const val PREF_STATES = "download_states"

        /**
         * Two at a time, matching the queue on the Dart side.
         *
         * It was an unbounded cached pool: queueing ten episodes started ten
         * transfers, which on a phone means ten streams fighting over one
         * connection — everything crawls, the episode somebody actually wanted
         * finishes last, and pausing one of them changes nothing anyone can
         * see because the other nine keep going.
         */
        private val executor = Executors.newFixedThreadPool(MAX_CONCURRENT)

        /** The newest task of each download. */
        private val activeTasks = ConcurrentHashMap<String, Task>()

        private val lastNotifiedAt = ConcurrentHashMap<String, Long>()
        private val stateLock = Any()

        /** The state table, read from preferences once per process. */
        private var cachedStates: JSONObject? = null
        private var lastPersistedAt = 0L

        private fun states(context: Context): JSONObject {
            cachedStates?.let { return it }
            val loaded = runCatching {
                JSONObject(prefs(context).getString(PREF_STATES, "{}") ?: "{}")
            }.getOrDefault(JSONObject())
            cachedStates = loaded
            return loaded
        }

        /** From memory, so Dart sees progress that has not been written out yet. */
        fun readStates(context: Context): String =
            synchronized(stateLock) { states(context).toString() }

        fun removeState(context: Context, id: String) {
            if (id.isBlank()) return
            synchronized(stateLock) {
                val json = states(context)
                json.remove(id)
                prefs(context).edit().putString(PREF_STATES, json.toString()).apply()
            }
        }

        private fun prefs(context: Context) =
            context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

        private fun notificationId(id: String): Int = 3000 + abs(id.hashCode() % 100000)
    }
}
