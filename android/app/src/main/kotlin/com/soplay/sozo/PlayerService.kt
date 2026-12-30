package com.soplay.sozo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.support.v4.media.session.PlaybackStateCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.media.session.MediaButtonReceiver

/**
 * The player's tile in the notification shade and on the lock screen.
 *
 * [PlayerMediaSession] on its own is invisible: it makes headset buttons work
 * and tells the system what is playing, but pulling down the shade while
 * watching offered nothing to pause with, and a locked screen showed no way
 * back into the episode. A MediaStyle notification is what draws that tile,
 * and Android only keeps one alive while a foreground service holds it — hence
 * a service whose entire job is to post one notification and keep it current.
 *
 * It owns no playback. The player itself lives in the Flutter engine inside
 * MainActivity; every button here goes back out through the session callback
 * to the Dart side, which is the same path the headset buttons already took.
 * That also means this service must never outlive the player page: the page's
 * `detach` stops it, and so does the activity being destroyed.
 *
 * Android versions this has to survive:
 *
 * | API | What changes here |
 * |-----|-------------------|
 * | 26  | Notification channel required. |
 * | 29  | The foreground type must be in the call as well as the manifest. |
 * | 31  | Starting a foreground service from the background throws. |
 * | 33  | `POST_NOTIFICATIONS`; denied, there is no tile and playback goes on. |
 * | 34  | `mediaPlayback` must be declared as a permission AND a manifest type. |
 */
class PlayerService : Service() {

    private val notificationManager by lazy {
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }

    private var session: PlayerMediaSession? = null
    private var posted: PlayerMediaSession.Shade? = null
    private var foreground = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val live = PlayerMediaSession.live
        if (live == null) {
            // Nothing to draw: either the player page has already gone, or a
            // media button arrived from a tile the system still remembers.
            // Stopping at once is also what keeps the five-second
            // startForegroundService deadline from biting.
            stopSelf()
            return START_NOT_STICKY
        }
        if (session !== live) {
            session?.onShadeChanged = null
            session = live
            posted = null
            live.onShadeChanged = { refresh() }
        }
        // Every button on the tile is a media-button pending intent aimed at
        // this service, and the session is what turns one into the command the
        // Dart side already handles for a headset press.
        MediaButtonReceiver.handleIntent(live.compat, intent)
        refresh()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        session?.onShadeChanged = null
        session = null
        if (foreground) {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            foreground = false
        }
        notificationManager.cancel(NOTIFICATION_ID)
        super.onDestroy()
    }

    /**
     * Reposts the tile if what it draws has moved. Called from the session on
     * every metadata and state change, which on a playing episode is several
     * times a second — the comparison is what keeps that from becoming a
     * notification update per tick.
     */
    private fun refresh() {
        val shade = session?.shade()
        if (shade == null) {
            // The session was stopped under us, which means the player page is
            // gone and the tile would point at nothing.
            stopSelf()
            return
        }
        if (shade == posted) return
        posted = shade
        val notification = build(shade)
        if (!foreground) {
            foreground = enterForeground(notification)
            // Android 12 refuses a foreground start from the background. The
            // tile is still worth posting — it will live as long as the
            // process does, which covers the case this guards against — so the
            // notification goes up either way and only the service's promotion
            // is lost.
            if (!foreground) notifyQuietly(notification)
        } else {
            notifyQuietly(notification)
        }
    }

    private fun enterForeground(notification: Notification): Boolean = try {
        ServiceCompat.startForeground(
            this,
            NOTIFICATION_ID,
            notification,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            } else {
                0
            },
        )
        true
    } catch (_: Exception) {
        // On 12+ this is ForegroundServiceStartNotAllowedException whenever the
        // app was not in the foreground at the moment of the start. Nothing
        // here is worth taking the process down for: none of it stops the
        // episode playing, and the caller falls back to a plain notification.
        false
    }

    /** Posting can throw when POST_NOTIFICATIONS was refused. */
    private fun notifyQuietly(notification: Notification) {
        runCatching { notificationManager.notify(NOTIFICATION_ID, notification) }
    }

    private fun build(shade: PlayerMediaSession.Shade): Notification {
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_sozo)
            // The page attaches before it has any metadata, and the first
            // post cannot wait for it: Android gives a service five seconds
            // from startForegroundService to show a notification or it kills
            // the process. A blank title for that one frame would read as a
            // broken tile.
            .setContentTitle(shade.title.ifBlank { "Sozo" })
            .setContentText(shade.subtitle)
            .setLargeIcon(shade.art)
            .setContentIntent(openAppIntent())
            .setDeleteIntent(
                MediaButtonReceiver.buildMediaButtonPendingIntent(
                    this,
                    PlaybackStateCompat.ACTION_STOP,
                )
            )
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(true)
            .setShowWhen(false)
            // Swiping a paused episode away is how somebody says they are
            // done; while it is playing the tile must stay put.
            .setOngoing(shade.playing)

        var compactFirst = 0
        if (shade.hasPrev) {
            builder.addAction(
                action(
                    R.drawable.ic_pip_prev,
                    shade.labels["prev"] ?: "Previous",
                    PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS,
                )
            )
            compactFirst = 1
        }
        builder.addAction(
            action(
                replayIcon(shade.seekSeconds),
                shade.labels["rewind"] ?: "Rewind ${shade.seekSeconds}s",
                PlaybackStateCompat.ACTION_REWIND,
            )
        )
        builder.addAction(
            if (shade.playing) {
                action(
                    R.drawable.ic_pip_pause,
                    shade.labels["pause"] ?: "Pause",
                    PlaybackStateCompat.ACTION_PAUSE,
                )
            } else {
                action(
                    R.drawable.ic_pip_play,
                    shade.labels["play"] ?: "Play",
                    PlaybackStateCompat.ACTION_PLAY,
                )
            }
        )
        builder.addAction(
            action(
                forwardIcon(shade.seekSeconds),
                shade.labels["forward"] ?: "Forward ${shade.seekSeconds}s",
                PlaybackStateCompat.ACTION_FAST_FORWARD,
            )
        )
        if (shade.hasNext) {
            builder.addAction(
                action(
                    R.drawable.ic_pip_next,
                    shade.labels["next"] ?: "Next episode",
                    PlaybackStateCompat.ACTION_SKIP_TO_NEXT,
                )
            )
        }

        builder.setStyle(
            androidx.media.app.NotificationCompat.MediaStyle()
                .setMediaSession(shade.token)
                // The collapsed tile fits three: the two skips around
                // play/pause, which are the ones somebody reaches for without
                // looking. Episode navigation stays in the expanded view.
                .setShowActionsInCompactView(compactFirst, compactFirst + 1, compactFirst + 2)
        )
        return builder.build()
    }

    private fun action(icon: Int, title: String, playbackAction: Long) =
        NotificationCompat.Action(
            icon,
            title,
            MediaButtonReceiver.buildMediaButtonPendingIntent(this, playbackAction),
        )

    private fun replayIcon(seconds: Int) = when (seconds) {
        5 -> R.drawable.ic_pip_replay_5
        10 -> R.drawable.ic_pip_replay_10
        30 -> R.drawable.ic_pip_replay_30
        else -> R.drawable.ic_pip_replay
    }

    private fun forwardIcon(seconds: Int) = when (seconds) {
        5 -> R.drawable.ic_pip_forward_5
        10 -> R.drawable.ic_pip_forward_10
        30 -> R.drawable.ic_pip_forward_30
        else -> R.drawable.ic_pip_forward
    }

    /** Tapping the tile goes back to the episode rather than to the home feed. */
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
            getString(R.string.now_playing_channel),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        notificationManager.createNotificationChannel(channel)
    }

    companion object {
        private const val CHANNEL_ID = "soplay_now_playing"
        private const val NOTIFICATION_ID = 7301

        /**
         * Raises the tile for the session the player page has just started.
         *
         * Defensive on purpose: the page attaches from its own `initState`,
         * which is a foreground push today, but a PiP restore or a tap on this
         * very notification could put that behind an activity that is not yet
         * resumed, and on Android 12+ a foreground start from there throws at
         * the caller rather than in the service.
         */
        fun show(context: Context) {
            val intent = Intent(context, PlayerService::class.java)
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            }.onFailure {
                // Refused from the background. A plain start still binds the
                // service long enough for it to post the tile itself, and if
                // even that is refused there is simply no tile — never a crash
                // in the middle of playback.
                runCatching { context.startService(intent) }
            }
        }

        fun hide(context: Context) {
            runCatching { context.stopService(Intent(context, PlayerService::class.java)) }
        }
    }
}
