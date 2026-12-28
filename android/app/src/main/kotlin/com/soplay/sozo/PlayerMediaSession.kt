package com.soplay.sozo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.SystemClock
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * The player's media session, live while the player page is open: headset
 * and Bluetooth buttons reach the player, and the system knows what is
 * playing. Commands go to [onCommand] as (action, positionMs).
 *
 * The session alone is invisible. What the viewer actually sees — the tile in
 * the shade and on the lock screen, with the poster and a pause button — is a
 * MediaStyle notification, and Android will only keep one of those alive while
 * a foreground service owns it. [PlayerService] is that owner; this class keeps
 * the snapshot it draws from ([shade]) and tells it, through [onShadeChanged],
 * whenever one of those fields moves. Everything the notification needs goes
 * through here because this is the only object that sees every metadata and
 * state update from the Dart side.
 */
class PlayerMediaSession(
    private val context: Context,
    private val onCommand: (String, Long?) -> Unit,
) {
    private var session: MediaSessionCompat? = null
    private val artLoader = Executors.newSingleThreadExecutor()
    private var artUrl: String? = null
    private var art: Bitmap? = null
    private var metadata = MediaMetadataCompat.Builder()

    private var title: String = ""
    private var subtitle: String? = null
    private var playing = false
    private var hasPrev = false
    private var hasNext = false
    private var seekSeconds = 10
    private var labels: Map<String, String> = emptyMap()

    /**
     * Called whenever something the notification draws has changed. The
     * service sets this; while nothing is listening the session behaves
     * exactly as it did before the notification existed.
     */
    var onShadeChanged: (() -> Unit)? = null

    private val callback = object : MediaSessionCompat.Callback() {
        override fun onPlay() = onCommand("play", null)
        override fun onPause() = onCommand("pause", null)
        override fun onStop() = onCommand("pause", null)
        override fun onSeekTo(pos: Long) = onCommand("seek", pos)
        override fun onFastForward() = onCommand("forward", null)
        override fun onRewind() = onCommand("rewind", null)
        override fun onSkipToNext() = onCommand("next", null)
        override fun onSkipToPrevious() = onCommand("prev", null)
    }

    fun start() {
        if (session != null) return
        session = MediaSessionCompat(context, "SozoPlayer").apply {
            setCallback(callback)
            isActive = true
        }
        live = this
    }

    /** The session token the notification's MediaStyle is pinned to. */
    val token: MediaSessionCompat.Token?
        get() = session?.sessionToken

    /**
     * The session itself, for [PlayerService] to hand media-button intents
     * back to. A token is enough to draw with but not to dispatch a key press,
     * and the service is in this same process, so there is no need to go round
     * through a controller.
     */
    internal val compat: MediaSessionCompat?
        get() = session

    /**
     * The localised names of the transport buttons, as the Dart side sends
     * them for the PiP actions. The media notification wants the same words,
     * and asking for them twice over the channel would be two copies of the
     * same strings to keep in step.
     */
    fun setLabels(next: Map<String, String>) {
        if (next == labels) return
        labels = next
        onShadeChanged?.invoke()
    }

    /**
     * Everything the shade draws, or null while there is no session to pin a
     * notification to. A snapshot rather than live reads: the service compares
     * it with the last one it posted and stays quiet when nothing moved, which
     * matters because the Dart side pushes a playback state on every tick.
     */
    fun shade(): Shade? {
        val t = token ?: return null
        return Shade(
            token = t,
            title = title,
            subtitle = subtitle,
            playing = playing,
            hasPrev = hasPrev,
            hasNext = hasNext,
            seekSeconds = seekSeconds,
            art = art,
            labels = labels,
        )
    }

    data class Shade(
        val token: MediaSessionCompat.Token,
        val title: String,
        val subtitle: String?,
        val playing: Boolean,
        val hasPrev: Boolean,
        val hasNext: Boolean,
        val seekSeconds: Int,
        val art: Bitmap?,
        val labels: Map<String, String>,
    )

    fun setMetadata(title: String, subtitle: String?, durationMs: Long, artworkUrl: String?) {
        val s = session ?: return
        this.title = title
        this.subtitle = subtitle
        metadata = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
            .putString(MediaMetadataCompat.METADATA_KEY_DISPLAY_TITLE, title)
            .apply {
                if (!subtitle.isNullOrBlank()) {
                    putString(MediaMetadataCompat.METADATA_KEY_ARTIST, subtitle)
                    putString(MediaMetadataCompat.METADATA_KEY_DISPLAY_SUBTITLE, subtitle)
                }
                if (durationMs > 0) putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
            }
        if (artworkUrl != artUrl) {
            artUrl = artworkUrl
            art = null
            if (!artworkUrl.isNullOrBlank()) loadArt(artworkUrl)
        }
        art?.let { metadata.putBitmap(MediaMetadataCompat.METADATA_KEY_ART, it) }
        s.setMetadata(metadata.build())
        onShadeChanged?.invoke()
    }

    fun setState(
        playing: Boolean,
        positionMs: Long,
        speed: Float,
        hasPrev: Boolean,
        hasNext: Boolean,
        seekable: Boolean,
        seekSeconds: Int,
    ) {
        val s = session ?: return
        val drawnChanged = playing != this.playing ||
            hasPrev != this.hasPrev ||
            hasNext != this.hasNext ||
            seekSeconds != this.seekSeconds
        this.playing = playing
        this.hasPrev = hasPrev
        this.hasNext = hasNext
        this.seekSeconds = seekSeconds
        var actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_STOP
        if (seekable) {
            actions = actions or PlaybackStateCompat.ACTION_SEEK_TO or
                PlaybackStateCompat.ACTION_FAST_FORWARD or
                PlaybackStateCompat.ACTION_REWIND
        }
        if (hasPrev) actions = actions or PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS
        if (hasNext) actions = actions or PlaybackStateCompat.ACTION_SKIP_TO_NEXT
        s.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setState(
                    if (playing) PlaybackStateCompat.STATE_PLAYING else PlaybackStateCompat.STATE_PAUSED,
                    positionMs,
                    if (playing) speed else 0f,
                    SystemClock.elapsedRealtime(),
                )
                .build()
        )
        // The tile reads its own progress from the state we just set, so a
        // position tick alone is no reason to repost the notification — only
        // the buttons and the words on it are worth the binder traffic.
        if (drawnChanged) onShadeChanged?.invoke()
    }

    fun stop() {
        if (live === this) live = null
        artUrl = null
        art = null
        playing = false
        session?.let {
            it.isActive = false
            it.setCallback(null)
            it.release()
        }
        session = null
        // After the token is gone there is nothing for a MediaStyle to point
        // at, so the service is told to take the notification down.
        onShadeChanged?.invoke()
    }

    fun dispose() {
        stop()
        artLoader.shutdownNow()
    }

    private fun loadArt(url: String) {
        artLoader.execute {
            val bitmap = runCatching { fetch(url) }.getOrNull() ?: return@execute
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                if (url != artUrl) return@post
                art = bitmap
                session?.setMetadata(
                    metadata.putBitmap(MediaMetadataCompat.METADATA_KEY_ART, bitmap).build()
                )
                // The poster arrives seconds after the title, and until this
                // the tile is drawn with no large icon at all.
                onShadeChanged?.invoke()
            }
        }
    }

    private fun fetch(url: String): Bitmap? {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 8000
        conn.readTimeout = 8000
        return try {
            if (conn.responseCode !in 200..299) return null
            val bytes = conn.inputStream.use { it.readBytes() }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= 512 && bounds.outHeight / (sample * 2) >= 512) sample *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        /**
         * The session the player page is currently using, or null between
         * pages. [PlayerService] runs in the same process but is started by an
         * Intent and so cannot be handed the object; this is how it finds it.
         */
        @Volatile
        internal var live: PlayerMediaSession? = null
            private set
    }
}
