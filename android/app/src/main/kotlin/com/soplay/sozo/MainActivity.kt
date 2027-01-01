package com.soplay.sozo

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.net.Uri
import android.media.AudioManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Rational
import androidx.lifecycle.Lifecycle
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.soplay.sozo.widget.HomeWidgets
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt
import com.lagradost.cloudstream3.CloudStreamApp
import com.lagradost.cloudstream3.network.CloudflareKiller
import com.soplay.sozo.cloudstream.PluginHost
import com.soplay.sozo.cloudstream.RepoManager
import com.soplay.sozo.aniyomi.AniyomiHost
import com.soplay.sozo.aniyomi.AniyomiRepoManager
import com.soplay.sozo.manga.MangaHost
import com.soplay.sozo.manga.MangaRepoManager
import com.soplay.sozo.extensions.RepoFileIntent
import com.soplay.sozo.preview.FramePreview
import com.soplay.sozo.preview.HlsFramePreview
import com.soplay.sozo.torrent.TorrentServerBridge
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterAppCompatActivity() {

    private val channelName = "soplay/pip"
    private val platformChannelName = "soplay/platform"
    private val downloadChannelName = "soplay/downloads"

    // Its own scope rather than borrowing the CloudStream one: exporting a
    // download is a multi-gigabyte byte copy, and sharing a scope with the
    // plugin host would mean cancelling one cancels the other.
    private val downloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val systemControlsChannelName = "soplay/system_controls"
    private val deeplinkSettingsChannelName = "soplay/deeplink_settings"
    private val actionBroadcastName = "com.soplay.sozo.PIP_ACTION"
    private val actionExtraId = "action_id"

    private var methodChannel: MethodChannel? = null
    private var platformChannel: MethodChannel? = null
    private var downloadChannel: MethodChannel? = null
    private var systemControlsChannel: MethodChannel? = null
    private var glassPower: GlassPower? = null
    private var deeplinkSettingsChannel: MethodChannel? = null
    private var pipReceiver: BroadcastReceiver? = null

    private val playerSystemChannelName = "soplay/player_system"
    private var playerSystemChannel: MethodChannel? = null
    private var audioFocus: AudioFocusHelper? = null
    private var mediaSession: PlayerMediaSession? = null

    // Whether the player page itself holds the session. Audio focus taken for
    // a Short or a quiz clip must not be handed back while a full player is
    // open behind it — that player gives it back on its own, and the iOS side
    // makes the same distinction in NativePlayerSystem.
    private var playerSystemAttached = false

    // Auto-enter PiP on Home while playing. On 12+ the system does it from
    // the params; before that, onUserLeaveHint does.
    private var autoPip = false
    private var pipAspect = Rational(16, 9)
    private var pipSourceRect: Rect? = null
    private var pipActions: List<RemoteAction> = emptyList()
    private var pipLabels: Map<String, String> = emptyMap()
    private var pipExitPending = false
    private var notificationPermissionResult: MethodChannel.Result? = null

    // CloudStream plugin host (Android-only feature). Lazy so the runtime only
    // spins up if the feature is used.
    private val cloudstreamChannelName = "soplay/cloudstream"
    private var cloudstreamChannel: MethodChannel? = null
    private var previewChannel: MethodChannel? = null
    private var tilesChannel: MethodChannel? = null
    private val cloudstreamScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val pluginHost by lazy {
        // CloudflareKiller is constructed by plugins with no arguments, so it
        // can only get a Context from here. Installed alongside the host that
        // loads those plugins, which guarantees it happens before any of them
        // can run. Without it the killer degrades to a passthrough.
        CloudflareKiller.install(applicationContext)
        // NiceHttp — the HTTP layer inside the CloudStream library — reads
        // CloudStreamApp.context on the first request a plugin makes. Unset, it
        // throws NoClassDefFoundError on an OkHttp worker thread, which nothing
        // catches, and the process dies.
        CloudStreamApp.install(applicationContext)
        // And the OTHER context, the one the library's own WebViewResolver
        // reads. It is a different holder in a different package
        // (com.lagradost.api), and it was never set.
        //
        // With it null, resolveUsingWebView throws "No base context in
        // WebViewResolver" INSIDE a coroutine whose only handler is logError —
        // so nothing propagates. The resolver then polls for its full sixty
        // second timeout and returns nothing, and the screen says "no mirrors"
        // after a minute of spinning. Twenty-four of the eighty-two plugins in
        // the recommended repo reach that resolver, directly or through the
        // filemoon / streamwish / filesim / watchsb extractors that use it.
        com.lagradost.api.setContext(java.lang.ref.WeakReference(applicationContext))
        PluginHost(applicationContext)
    }
    private val repoManager by lazy { RepoManager(applicationContext, pluginHost) }

    private val aniyomiChannelName = "soplay/aniyomi"
    private var aniyomiChannel: MethodChannel? = null
    private val aniyomiHost by lazy { AniyomiHost(applicationContext) }
    private val aniyomiRepoManager by lazy { AniyomiRepoManager(applicationContext, aniyomiHost) }

    private val mangaChannelName = "soplay/manga"
    private var mangaChannel: MethodChannel? = null
    private val mangaHost by lazy { MangaHost(applicationContext) }
    private val mangaRepoManager by lazy { MangaRepoManager(applicationContext, mangaHost) }

    // Local HTTP bridge so a desktop soplay client on the same Wi-Fi can reach
    // the extension hosts. Opt-in via the soplay/bridge channel. See BridgeServer.
    private val bridgeChannelName = "soplay/bridge"
    private var bridgeChannel: MethodChannel? = null
    private val bridgePort = 8765
    private var bridgeServer: BridgeServer? = null

    // "Open with Sozo" on an extension index file (index.pb / index.min.json /
    // repo.json). Held until Dart asks for it — on a cold start the engine isn't
    // attached when the intent arrives.
    private val repoFileChannelName = "soplay/repo_file"
    private var repoFileChannel: MethodChannel? = null

    /// Owns the ExoPlayer instances that play encrypted streams. Held so the
    /// engine going away releases them — an ExoPlayer that outlives its texture
    /// keeps a decoder and a DRM session open, which on some devices is a
    /// hardware resource the next playback cannot get.
    private var drmPlayerHost: com.soplay.sozo.drm.DrmPlayerHost? = null
    private var homeWidgetChannel: MethodChannel? = null
    private var pendingWidgetAction: Map<String, Any?>? = null
    @Volatile private var pendingRepoFile: String? = null

    companion object {
        const val ACTION_PLAY_PAUSE = "play_pause"
        const val ACTION_REWIND = "rewind"
        const val ACTION_FORWARD = "forward"
        const val ACTION_PREV = "prev"
        const val ACTION_NEXT = "next"

        const val REQ_PLAY_PAUSE = 1
        const val REQ_REWIND = 2
        const val REQ_FORWARD = 3
        const val REQ_PREV = 4
        const val REQ_NEXT = 5
        const val REQ_NOTIFICATIONS = 42
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Whether this phone draws the glass's refraction or its blur.
        glassPower = GlassPower(applicationContext).also {
            it.attach(flutterEngine.dartExecutor.binaryMessenger)
        }
        // Home screen widgets: the app sends a snapshot to draw, and hears
        // about taps that opened it.
        homeWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sozo/home_widget"
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        (call.arguments as? String)?.let {
                            HomeWidgets.save(applicationContext, it)
                        }
                        result.success(true)
                    }
                    "takeLaunchAction" -> {
                        result.success(pendingWidgetAction)
                        pendingWidgetAction = null
                    }
                    // Whether this launcher can take a widget straight from the
                    // app, and the ask itself: the launcher shows its own "add
                    // to home screen" sheet. False where it cannot, so the app
                    // explains the long-press route instead.
                    "canPin" -> result.success(canPinWidgets())
                    // How many of each are on the home screen now — how the app
                    // learns a pin request was accepted.
                    "placed" -> {
                        val manager = android.appwidget.AppWidgetManager.getInstance(applicationContext)
                        fun count(c: Class<*>) = runCatching {
                            manager.getAppWidgetIds(android.content.ComponentName(applicationContext, c)).size
                        }.getOrDefault(0)
                        result.success(
                            mapOf(
                                "streak" to count(com.soplay.sozo.widget.StreakWidget::class.java),
                                "continue" to count(com.soplay.sozo.widget.ContinueWidgetMedium::class.java) +
                                    count(com.soplay.sozo.widget.ContinueWidgetSmall::class.java),
                            ),
                        )
                    }
                    "pin" -> {
                        val provider = when (call.arguments as? String) {
                            "streak" -> com.soplay.sozo.widget.StreakWidget::class.java
                            "small" -> com.soplay.sozo.widget.ContinueWidgetSmall::class.java
                            else -> com.soplay.sozo.widget.ContinueWidgetMedium::class.java
                        }
                        result.success(
                            canPinWidgets() && runCatching {
                                android.appwidget.AppWidgetManager.getInstance(applicationContext)
                                    .requestPinAppWidget(
                                        android.content.ComponentName(applicationContext, provider),
                                        null,
                                        null,
                                    )
                            }.getOrDefault(false),
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        }
        methodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        )
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "updatePiPActions" -> {
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: true
                    val hasPrev = call.argument<Boolean>("hasPrev") ?: false
                    val hasNext = call.argument<Boolean>("hasNext") ?: false
                    val seekSeconds = call.argument<Number>("seekSeconds")?.toInt() ?: 10
                    call.argument<Map<String, String>>("labels")?.let {
                        pipLabels = it
                        // The notification wants the same localised words as
                        // the PiP buttons, and this call is the only place
                        // they cross the channel.
                        mediaSession?.setLabels(it)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        applyPipActions(isPlaying, hasPrev, hasNext, seekSeconds)
                    }
                    result.success(true)
                }
                // The PiP button's own entry. It used to go through the
                // `floating` plugin, which builds its own params with nothing
                // but an aspect ratio: no actions and, more visibly, no source
                // rect, so the button's animation did not morph out of the
                // video the way pressing Home does.
                "enterPip" -> {
                    // The button can be pressed when auto-PiP is not armed —
                    // paused, or docked in the corner — and then the shape
                    // `setAutoPip` last pushed is stale or still the 16:9
                    // default. The button sends its own, so the window is cut
                    // from where the video actually is on screen right now.
                    readPipShape(call)
                    result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                enterPictureInPictureMode(buildPipParams())
                            } catch (_: Exception) {
                                false
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            try {
                                enterPictureInPictureMode()
                                true
                            } catch (_: Exception) {
                                false
                            }
                        }
                    )
                }
                "setAutoPip" -> {
                    autoPip = call.argument<Boolean>("enabled") ?: false
                    readPipShape(call)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) applyPipParams()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        platformChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            platformChannelName
        )
        platformChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isTv" -> result.success(isLeanbackDevice())
                "isEmulator" -> result.success(
                    Build.HARDWARE == "goldfish" || Build.HARDWARE == "ranchu" ||
                        Build.MODEL.startsWith("sdk_gphone") ||
                        Build.MODEL.contains("Android SDK built for") ||
                        Build.PRODUCT.startsWith("sdk_gphone")
                )
                "openExternalVideo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    val subtitles = call.argument<List<Map<String, String>>>("subtitles") ?: emptyList()
                    result.success(openExternalVideo(url, title, headers, subtitles))
                }
                // The package an apk on disk would install as, or null when the
                // file is not a readable apk. The in-app updater checks it before
                // handing the file to the installer.
                // After a refusal Android explains itself; after the second it
                // stops asking and stops explaining, which is the only way to
                // tell "denied for good" apart from "never asked".
                "notificationRationale" -> result.success(
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        shouldShowRequestPermissionRationale(
                            Manifest.permission.POST_NOTIFICATIONS
                        )
                )
                "openNotificationSettings" -> result.success(openNotificationSettings())
                "openAppSettings" -> result.success(openAppSettings())
                "apkPackageName" -> {
                    val path = call.argument<String>("path").orEmpty()
                    val name = try {
                        packageManager.getPackageArchiveInfo(path, 0)?.packageName
                    } catch (_: Throwable) {
                        null
                    }
                    result.success(name)
                }
                else -> result.notImplemented()
            }
        }

        downloadChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            downloadChannelName
        )
        downloadChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> requestNotificationPermission(result)
                "startDownload" -> {
                    val id = call.argument<String>("id").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    val url = call.argument<String>("url").orEmpty()
                    val localPath = call.argument<String>("localPath").orEmpty()
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    val kind = call.argument<String>("kind").orEmpty().ifBlank { "video" }
                    val pageUrls = call.argument<List<String>>("pageUrls") ?: emptyList()
                    val imageHeaders = call.argument<List<Map<String, String>>>("imageHeaders") ?: emptyList()
                    val isManga = kind == "manga"
                    // Manga has no single url; require the destination folder + page urls instead.
                    val missingArgs = if (isManga) {
                        id.isEmpty() || localPath.isEmpty() || pageUrls.isEmpty()
                    } else {
                        id.isEmpty() || url.isEmpty() || localPath.isEmpty()
                    }
                    if (missingArgs) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, DownloadForegroundService::class.java)
                        .setAction(DownloadForegroundService.ACTION_START)
                        .putExtra(DownloadForegroundService.EXTRA_ID, id)
                        .putExtra(DownloadForegroundService.EXTRA_TITLE, title)
                        .putExtra(DownloadForegroundService.EXTRA_URL, url)
                        .putExtra(DownloadForegroundService.EXTRA_LOCAL_PATH, localPath)
                        .putExtra(DownloadForegroundService.EXTRA_KIND, kind)
                        .putExtra(DownloadForegroundService.EXTRA_VIDEO_HEIGHT, call.argument<Int>("videoHeight") ?: 0)
                        .putExtra(DownloadForegroundService.EXTRA_SEGMENT_RELAY, call.argument<String>("segmentRelay"))
                        .putExtra(
                            DownloadForegroundService.EXTRA_WIFI_ONLY,
                            call.argument<Boolean>("wifiOnly") ?: false
                        )
                        .putExtra(
                            DownloadForegroundService.EXTRA_PAGE_URLS_JSON,
                            JSONArray(pageUrls).toString()
                        )
                        .putExtra(
                            DownloadForegroundService.EXTRA_HEADERS_JSON,
                            JSONObject(headers).toString()
                        )
                        .putExtra(
                            DownloadForegroundService.EXTRA_IMAGE_HEADERS_JSON,
                            JSONArray(imageHeaders).toString()
                        )
                    // Android 12+ throws when a foreground service is started
                    // from the background. Reported as `false` rather than left
                    // to crash: the queue can then record why nothing happened,
                    // instead of a download that silently never starts.
                    val started = try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        true
                    } catch (e: Exception) {
                        false
                    }
                    result.success(started)
                }
                "getDownloadStates" -> {
                    result.success(DownloadForegroundService.readStates(this))
                }
                // Free bytes on the volume the downloads live on.
                //
                // Dart has no portable API for this, and starting a two-gigabyte
                // download onto a phone with 40 MB left breaks far more than
                // this feature. `getUsableSpace` is what the app may actually
                // write, which is not the same as the partition's free space on
                // a device with a storage quota.
                "freeSpaceBytes" -> {
                    val dir = call.argument<String>("path")?.let { java.io.File(it) }?.takeIf { it.exists() }
                        ?: filesDir ?: cacheDir
                    result.success(dir?.usableSpace ?: 0L)
                }
                "cancelDownload" -> {
                    val id = call.argument<String>("id").orEmpty()
                    startService(
                        Intent(this, DownloadForegroundService::class.java)
                            .setAction(DownloadForegroundService.ACTION_CANCEL)
                            .putExtra(DownloadForegroundService.EXTRA_ID, id)
                    )
                    result.success(null)
                }
                "pauseDownload" -> {
                    val id = call.argument<String>("id").orEmpty()
                    startService(
                        Intent(this, DownloadForegroundService::class.java)
                            .setAction(DownloadForegroundService.ACTION_PAUSE)
                            .putExtra(DownloadForegroundService.EXTRA_ID, id)
                    )
                    result.success(null)
                }
                // Copies a finished download into the shared Downloads folder,
                // where a file manager, a USB cable or another player can
                // actually reach it. Off the main thread: this is a byte copy
                // of a file that is routinely several gigabytes, and doing it
                // on the UI thread would freeze the app for the duration.
                "exportToDownloads" -> {
                    val path = call.argument<String>("path").orEmpty()
                    val name = call.argument<String>("name").orEmpty()
                    downloadScope.launch {
                        val outcome = runCatching {
                            DownloadExporter.exportToDownloads(applicationContext, path, name)
                        }
                        withContext(Dispatchers.Main) {
                            outcome
                                .onSuccess { result.success(it) }
                                .onFailure {
                                    result.error(
                                        "export_failed",
                                        it.message ?: "Could not save to Downloads",
                                        null
                                    )
                                }
                        }
                    }
                }
                "removeDownloadState" -> {
                    val id = call.argument<String>("id").orEmpty()
                    DownloadForegroundService.removeState(this, id)
                    result.success(null)
                }
                "cancelAllDownloads" -> {
                    startService(
                        Intent(this, DownloadForegroundService::class.java)
                            .setAction(DownloadForegroundService.ACTION_CANCEL_ALL)
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        systemControlsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            systemControlsChannelName
        )
        systemControlsChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getVolume" -> result.success(getMusicVolume())
                "setVolume" -> {
                    val value = call.argument<Number>("value")?.toDouble() ?: 1.0
                    setMusicVolume(value)
                    result.success(getMusicVolume())
                }
                "getBrightness" -> result.success(getWindowBrightness())
                "setBrightness" -> {
                    val value = call.argument<Number>("value")?.toDouble() ?: 0.5
                    setWindowBrightness(value)
                    result.success(getWindowBrightness())
                }
                "resetBrightness" -> {
                    resetWindowBrightness()
                    result.success(true)
                }
                // Name resolution for the extension runtimes. Returns what is
                // actually in force, which is not always what was asked for: a
                // resolver that cannot be built falls back to the system one
                // rather than leaving the app unable to reach anything.
                "setExtensionDns" -> {
                    val id = call.argument<String>("id")
                    result.success(ExtensionDns.apply(applicationContext, id))
                }
                "getExtensionDns" -> result.success(ExtensionDns.current())
                else -> result.notImplemented()
            }
        }

        playerSystemChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            playerSystemChannelName
        )
        playerSystemChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "attach" -> {
                    audioFocusHelper().watchNoisy()
                    val session = mediaSession ?: PlayerMediaSession(this) { action, pos ->
                        runOnUiThread {
                            playerSystemChannel?.invokeMethod(
                                "mediaCommand",
                                mapOf("action" to action, "positionMs" to pos)
                            )
                        }
                    }.also { mediaSession = it }
                    session.start()
                    session.setLabels(pipLabels)
                    playerSystemAttached = true
                    // The session on its own is invisible; this is what puts
                    // the tile in the shade and on the lock screen.
                    PlayerService.show(applicationContext)
                    result.success(true)
                }
                "detach" -> {
                    playerSystemAttached = false
                    PlayerService.hide(applicationContext)
                    audioFocus?.release()
                    mediaSession?.stop()
                    result.success(true)
                }
                // Lazily built, because Shorts, the hero trailer and the quiz
                // ask for focus without ever attaching a session: they have no
                // media session and no transport controls, only sound.
                "requestAudioFocus" -> result.success(audioFocusHelper().request())
                "releaseAudio" -> {
                    // Ignored while the player page is open, which hands the
                    // focus back itself when it closes. Without this, a Short
                    // scrolled away above an open player would abandon the
                    // player's focus and leave it playing without it.
                    if (!playerSystemAttached) audioFocus?.abandon()
                    result.success(true)
                }
                "setMetadata" -> {
                    mediaSession?.setMetadata(
                        call.argument<String>("title") ?: "",
                        call.argument<String>("subtitle"),
                        call.argument<Number>("durationMs")?.toLong() ?: 0L,
                        call.argument<String>("artworkUrl"),
                    )
                    result.success(true)
                }
                "setPlaybackState" -> {
                    mediaSession?.setState(
                        call.argument<Boolean>("playing") ?: false,
                        call.argument<Number>("positionMs")?.toLong() ?: 0L,
                        call.argument<Number>("speed")?.toFloat() ?: 1f,
                        call.argument<Boolean>("hasPrev") ?: false,
                        call.argument<Boolean>("hasNext") ?: false,
                        call.argument<Boolean>("seekable") ?: true,
                        call.argument<Number>("seekSeconds")?.toInt() ?: 10,
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        deeplinkSettingsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            deeplinkSettingsChannelName
        )
        deeplinkSettingsChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "openDefaultLinksSettings" -> {
                    result.success(openDefaultLinksSettings())
                }
                else -> result.notImplemented()
            }
        }

        cloudstreamChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            cloudstreamChannelName
        )
        cloudstreamChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "listProviders" -> csAsync(result) { pluginHost.providersJson() }
                // Which of these ids are installed, for the home-screen widget.
                "hasSources" -> {
                    val ids = call.argument<List<String>>("ids").orEmpty()
                    csAsync(result) {
                        repoManager.ensureLoaded()
                        JSONArray(ids.filter { pluginHost.has(it) }).toString()
                    }
                }
                "ensureLoaded" -> csAsync(result) {
                    repoManager.ensureLoaded(); pluginHost.providersJson()
                }
                "listRepos" -> csAsync(result) { repoManager.listReposJson() }
                "installedPlugins" -> csAsync(result) { repoManager.installedPluginsJson() }
                "removeRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { repoManager.removeRepo(url) }
                }
                "addRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) {
                        repoManager.addRepo(url) { current, total ->
                            // Push live "N / M installed" to the Flutter install UI.
                            runOnUiThread {
                                cloudstreamChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "listRepoPlugins" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { repoManager.listRepoPluginsJson(url) }
                }
                "installPlugin" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val internalName = call.argument<String>("internalName").orEmpty()
                    csAsync(result) {
                        repoManager.installPlugin(url, internalName) { current, total ->
                            runOnUiThread {
                                cloudstreamChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "openPluginSettings" -> {
                    val internalName = call.argument<String>("internalName").orEmpty()
                    csAsync(result) {
                        repoManager.ensureLoaded(); pluginHost.openSettings(internalName)
                    }
                }
                "uninstallPlugin" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val internalName = call.argument<String>("internalName").orEmpty()
                    csAsync(result) { repoManager.uninstallPlugin(url, internalName).toString() }
                }
                "checkUpdates" -> {
                    csAsync(result) {
                        repoManager.checkUpdates { current, total ->
                            runOnUiThread {
                                cloudstreamChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "getMainPage" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.getMainPageJson(provider, page) }
                }
                "getGenres" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.getGenresJson(provider) }
                }
                "getSection" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.getSectionJson(provider, data, page) }
                }
                "search" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val query = call.argument<String>("query").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.searchJson(provider, query, page) }
                }
                "load" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.loadJson(provider, url) }
                }
                "loadLinks" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    csAsync(result) { repoManager.ensureLoaded(); pluginHost.loadLinksJson(provider, data) }
                }
                "cloudflareInfo" -> {
                    val id = call.argument<String>("id").orEmpty()
                    csAsync(result) { pluginHost.cloudflareInfo(id) }
                }
                else -> result.notImplemented()
            }
        }

        aniyomiChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            aniyomiChannelName
        )
        aniyomiChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "listProviders" -> csAsync(result) { aniyomiHost.providersJson(call.langs()) }
                // Which of these ids are installed, for the home-screen widget.
                "hasSources" -> {
                    val ids = call.argument<List<String>>("ids").orEmpty()
                    csAsync(result) {
                        aniyomiRepoManager.ensureLoaded()
                        JSONArray(ids.filter { aniyomiHost.has(it) }).toString()
                    }
                }
                "ensureLoaded" -> csAsync(result) {
                    aniyomiRepoManager.ensureLoaded(); aniyomiHost.providersJson(call.langs())
                }
                "listRepos" -> csAsync(result) { aniyomiRepoManager.listReposJson() }
                "removeRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { aniyomiRepoManager.removeRepo(url) }
                }
                "addRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) {
                        aniyomiRepoManager.addRepo(url) { current, total ->
                            runOnUiThread {
                                aniyomiChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "addRepoFile" -> {
                    val path = call.argument<String>("path").orEmpty()
                    val name = call.argument<String>("name").orEmpty()
                    csAsync(result) {
                        aniyomiRepoManager.addRepoFile(path, name) { current, total ->
                            runOnUiThread {
                                aniyomiChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "checkUpdates" -> {
                    csAsync(result) {
                        aniyomiRepoManager.checkUpdates { current, total ->
                            runOnUiThread {
                                aniyomiChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "getMainPage" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.getMainPageJson(provider, page) }
                }
                "getSection" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.getSectionJson(provider, data, page) }
                }
                "getGenres" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.getGenresJson(provider) }
                }
                "search" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val query = call.argument<String>("query").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.searchJson(provider, query, page) }
                }
                "load" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.loadJson(provider, url) }
                }
                "loadLinks" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.loadLinksJson(provider, data) }
                }
                "getPreferences" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.getPrefsJson(provider) }
                }
                "setPreference" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val key = call.argument<String>("key").orEmpty()
                    val type = call.argument<String>("type").orEmpty()
                    val value = call.argument<Any>("value")
                    csAsync(result) { aniyomiRepoManager.ensureLoaded(); aniyomiHost.setPrefJson(provider, key, value, type) }
                }
                "cloudflareInfo" -> {
                    val id = call.argument<String>("id").orEmpty()
                    csAsync(result) { aniyomiHost.cloudflareInfo(id) }
                }
                else -> result.notImplemented()
            }
        }

        mangaChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            mangaChannelName
        )
        mangaChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "listProviders" -> csAsync(result) { mangaHost.providersJson(call.langs()) }
                // Which of these ids are installed, for the home-screen widget.
                "hasSources" -> {
                    val ids = call.argument<List<String>>("ids").orEmpty()
                    csAsync(result) {
                        mangaRepoManager.ensureLoaded()
                        JSONArray(ids.filter { mangaHost.has(it) }).toString()
                    }
                }
                "ensureLoaded" -> csAsync(result) {
                    mangaRepoManager.ensureLoaded(); mangaHost.providersJson(call.langs())
                }
                "listRepos" -> csAsync(result) { mangaRepoManager.listReposJson() }
                "removeRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { mangaRepoManager.removeRepo(url) }
                }
                "addRepo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) {
                        mangaRepoManager.addRepo(url) { current, total ->
                            runOnUiThread {
                                mangaChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "addRepoFile" -> {
                    val path = call.argument<String>("path").orEmpty()
                    val name = call.argument<String>("name").orEmpty()
                    csAsync(result) {
                        mangaRepoManager.addRepoFile(path, name) { current, total ->
                            runOnUiThread {
                                mangaChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "checkUpdates" -> {
                    csAsync(result) {
                        mangaRepoManager.checkUpdates { current, total ->
                            runOnUiThread {
                                mangaChannel?.invokeMethod(
                                    "installProgress",
                                    mapOf("current" to current, "total" to total),
                                )
                            }
                        }.toString()
                    }
                }
                "getMainPage" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.getMainPageJson(provider, page) }
                }
                "getSection" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.getSectionJson(provider, data, page) }
                }
                "getGenres" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.getGenresJson(provider) }
                }
                "search" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val query = call.argument<String>("query").orEmpty()
                    val page = call.argument<Int>("page") ?: 1
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.searchJson(provider, query, page) }
                }
                "load" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val url = call.argument<String>("url").orEmpty()
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.loadJson(provider, url) }
                }
                "pageList" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val data = call.argument<String>("data").orEmpty()
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.pageListJson(provider, data) }
                }
                "getPreferences" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.getPrefsJson(provider) }
                }
                "setPreference" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    val key = call.argument<String>("key").orEmpty()
                    val type = call.argument<String>("type").orEmpty()
                    val value = call.argument<Any>("value")
                    csAsync(result) { mangaRepoManager.ensureLoaded(); mangaHost.setPrefJson(provider, key, value, type) }
                }
                "cloudflareInfo" -> {
                    val id = call.argument<String>("id").orEmpty()
                    csAsync(result) { mangaHost.cloudflareInfo(id) }
                }
                else -> result.notImplemented()
            }
        }

        repoFileChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            repoFileChannelName,
        )
        repoFileChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                // Consume-once: the dialog must not reappear on every resume.
                "takePending" -> {
                    val pending = pendingRepoFile
                    pendingRepoFile = null
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }

        drmPlayerHost = com.soplay.sozo.drm.DrmPlayerHost(
            applicationContext,
            flutterEngine.renderer,
            flutterEngine.dartExecutor.binaryMessenger,
        )

        previewChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "soplay/preview",
        )
        previewChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                    val warmMs = (call.argument<Number>("warmMs") ?: -1).toLong()
                    val hls = call.argument<Boolean>("hls") == true
                    cloudstreamScope.launch {
                        val token = call.argument<Number>("generation")?.toLong()
                        val progressive = call.argument<Boolean>("progressive") == true
                        val opened = if (hls) HlsFramePreview.open(applicationContext, url, token ?: 0L, progressive)
                            else if (token != null) FramePreview.open(url, headers, warmMs, token)
                            else FramePreview.open(url, headers, warmMs)
                        withContext(Dispatchers.Main) { result.success(opened) }
                    }
                }
                "frame" -> {
                    val posMs = (call.argument<Number>("posMs") ?: 0).toLong()
                    val hls = call.argument<Boolean>("hls") == true
                    cloudstreamScope.launch {
                        val token = call.argument<Number>("generation")?.toLong()
                        val bytes = if (hls) HlsFramePreview.frame(posMs, token ?: 0L)
                            else if (token != null) FramePreview.frame(posMs, sessionId = token)
                            else FramePreview.frame(posMs)
                        withContext(Dispatchers.Main) { result.success(bytes) }
                    }
                }
                // Off the platform thread like open/frame: close() can contend with a
                // still-running open(), and blocking here would freeze the whole UI.
                "close" -> {
                    val hls = call.argument<Boolean>("hls") == true
                    cloudstreamScope.launch {
                        val token = call.argument<Number>("generation")?.toLong()
                        if (hls) HlsFramePreview.close(token ?: 0L)
                        else if (token != null) FramePreview.close(token) else FramePreview.close()
                        withContext(Dispatchers.Main) { result.success(true) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Sharp zoom on a manga page. See PageTiles: the whole point is that
        // nothing here ever holds a full-size bitmap, so every call is off the
        // platform thread — a region of a large JPEG is tens of milliseconds
        // and the reader is being panned while it runs.
        tilesChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "soplay/tiles",
        )
        tilesChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val path = call.argument<String>("path").orEmpty()
                    cloudstreamScope.launch {
                        val opened = com.soplay.sozo.tiles.PageTiles.open(path)
                        withContext(Dispatchers.Main) { result.success(opened) }
                    }
                }
                "region" -> {
                    val handle = (call.argument<Number>("handle") ?: 0).toLong()
                    val left = (call.argument<Number>("left") ?: 0).toInt()
                    val top = (call.argument<Number>("top") ?: 0).toInt()
                    val right = (call.argument<Number>("right") ?: 0).toInt()
                    val bottom = (call.argument<Number>("bottom") ?: 0).toInt()
                    val sample = (call.argument<Number>("sampleSize") ?: 1).toInt()
                    cloudstreamScope.launch {
                        val bytes = com.soplay.sozo.tiles.PageTiles.region(
                            handle, left, top, right, bottom, sample,
                        )
                        withContext(Dispatchers.Main) { result.success(bytes) }
                    }
                }
                "close" -> {
                    val handle = (call.argument<Number>("handle") ?: 0).toLong()
                    cloudstreamScope.launch {
                        com.soplay.sozo.tiles.PageTiles.close(handle)
                        withContext(Dispatchers.Main) { result.success(true) }
                    }
                }
                "closeAll" -> {
                    cloudstreamScope.launch {
                        com.soplay.sozo.tiles.PageTiles.closeAll()
                        withContext(Dispatchers.Main) { result.success(true) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        setupBridgeChannel(flutterEngine)
        // Restart the bridge if the user had "share sources to desktop" on.
        if (bridgePrefs().getBoolean("enabled", false)) startBridgeServer()
    }

    /** True on Android TV / Google TV / Fire TV, false on phones and tablets.
     *
     *  All three checks are OR'd on purpose: Fire TV has historically not
     *  reported UI_MODE_TYPE_TELEVISION, and some cheap TV boxes ship without
     *  FEATURE_LEANBACK while still declaring the leanback software feature.
     *  Anything that throws falls through to false, i.e. the phone path. */
    private fun isLeanbackDevice(): Boolean = try {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature("android.software.leanback")
    } catch (_: Throwable) {
        false
    }

    /**
     * Hands a stream to whatever video app the user picks (VLC, MX Player, …).
     *
     * Returns false when nothing on the device can handle it, so Dart can show
     * a real message instead of the user staring at an unchanged screen.
     *
     * Headers are best-effort only. MX Player reads a "headers" String[] extra
     * (alternating key/value); VLC has no such contract and ignores it. Callers
     * must not assume a gated stream survives this trip — ExternalPlayer
     * warns up front instead.
     */
    private fun openExternalVideo(
        url: String,
        title: String,
        headers: Map<String, String>,
        subtitles: List<Map<String, String>> = emptyList(),
    ): Boolean {
        if (url.isBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(Uri.parse(url), "video/*")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                if (title.isNotBlank()) putExtra("title", title)
                if (headers.isNotEmpty()) {
                    val flat = ArrayList<String>(headers.size * 2)
                    headers.forEach { (k, v) -> flat.add(k); flat.add(v) }
                    putExtra("headers", flat.toTypedArray())
                }
                val subs = subtitles.mapNotNull { s ->
                    val u = s["url"]?.takeIf { it.startsWith("http") } ?: return@mapNotNull null
                    Uri.parse(u) to (s["label"] ?: "")
                }
                if (subs.isNotEmpty()) {
                    // MX Player: every track, named, the first switched on.
                    putExtra("subs", subs.map { it.first }.toTypedArray<android.os.Parcelable>())
                    putExtra("subs.name", subs.map { it.second }.toTypedArray())
                    putExtra("subs.enable", arrayOf<android.os.Parcelable>(subs.first().first))
                    // VLC: one track.
                    putExtra("subtitles_location", subs.first().first.toString())
                }
            }
            val chooser = Intent.createChooser(intent, title.ifBlank { getString(R.string.open_in_player) })
            if (intent.resolveActivity(packageManager) == null) return false
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun bridgePrefs() = getSharedPreferences("sozo_bridge", Context.MODE_PRIVATE)

    /** Control channel for the desktop-sharing bridge: enable/disable + status
     *  (the shareable `http://<lan-ip>:8765/?t=<token>` link). */
    private fun setupBridgeChannel(flutterEngine: FlutterEngine) {
        bridgeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, bridgeChannelName)
        bridgeChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getStatus" -> result.success(bridgeStatus())
                "setEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    bridgePrefs().edit().putBoolean("enabled", enabled).apply()
                    if (enabled) {
                        startBridgeServer()
                    } else {
                        stopBridgeServer()
                        bridgePrefs().edit().remove("token").apply()
                    }
                    result.success(bridgeStatus())
                }
                "getSharedProviders" -> result.success(sharedProvidersConfig())
                "setSharedProviders" -> {
                    val shareAll = call.argument<Boolean>("shareAll") ?: true
                    val ids = call.argument<List<String>>("ids") ?: emptyList()
                    bridgePrefs().edit()
                        .putBoolean("share_all", shareAll)
                        .putStringSet("shared_ids", ids.toSet())
                        .apply()
                    result.success(sharedProvidersConfig())
                }
                else -> result.notImplemented()
            }
        }

        // Embedded TorrServer. Registers its own channel rather than adding
        // another handler here — the native side is only "load Go, bind a
        // port"; adding torrents and reading their state is plain HTTP from
        // Dart. See torrent/TorrentServerBridge.kt.
        TorrentServerBridge.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    /** Current share selection: `{shareAll, ids}`. `shareAll` (default true) means
     *  every provider is exposed; otherwise only the ids in the set are served. */
    private fun sharedProvidersConfig(): Map<String, Any?> {
        val prefs = bridgePrefs()
        return mapOf(
            "shareAll" to prefs.getBoolean("share_all", true),
            "ids" to (prefs.getStringSet("shared_ids", emptySet()) ?: emptySet()).toList(),
        )
    }

    /** The allow-list the [BridgeServer] filters by, or null when sharing all. */
    private fun sharedIdsOrNull(): Set<String>? {
        val prefs = bridgePrefs()
        if (prefs.getBoolean("share_all", true)) return null
        return (prefs.getStringSet("shared_ids", emptySet()) ?: emptySet()).toSet()
    }

    private fun bridgeStatus(): Map<String, Any?> {
        val running = bridgeServer != null
        val ip = localIpAddress()
        val token = bridgeToken()
        return mapOf(
            "enabled" to running,
            "port" to bridgePort,
            "ip" to ip,
            // The token rides in the link so pasting it on the PC is still the
            // whole setup; see BridgeServer for why every request needs it.
            "link" to if (running && ip != null && token != null) {
                "http://$ip:$bridgePort/?t=$token"
            } else {
                null
            },
        )
    }

    /** The bridge's access token, or null when sharing is off. */
    private fun bridgeToken(): String? =
        bridgePrefs().getString("token", null)?.takeIf { it.isNotEmpty() }

    /** A fresh random token, minted each time sharing is switched on so a link
     *  handed out earlier stops working once the user turns sharing off. It is
     *  kept while sharing stays on, so a restart does not break the PC's saved
     *  link. */
    private fun ensureBridgeToken(): String {
        bridgeToken()?.let { return it }
        val bytes = ByteArray(18)
        java.security.SecureRandom().nextBytes(bytes)
        val token = android.util.Base64.encodeToString(
            bytes,
            android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP or android.util.Base64.NO_PADDING,
        )
        bridgePrefs().edit().putString("token", token).apply()
        return token
    }

    /** Start the local HTTP bridge so a same-Wi-Fi desktop client can reach the
     *  extension hosts on `http://<lan-ip>:8765`. */
    private fun startBridgeServer() {
        if (bridgeServer != null) return
        ensureBridgeToken()
        try {
            val server = BridgeServer(
                bridgePort,
                { pluginHost }, { repoManager },
                { aniyomiHost }, { aniyomiRepoManager },
                { mangaHost }, { mangaRepoManager },
                { sharedIdsOrNull() },
                { bridgeToken() },
            )
            server.start()
            bridgeServer = server
        } catch (_: Throwable) {
        }
    }

    private fun stopBridgeServer() {
        try { bridgeServer?.stop() } catch (_: Throwable) {}
        bridgeServer = null
    }

    /** First site-local IPv4 (the Wi-Fi LAN address) for the shareable link. */
    private fun localIpAddress(): String? {
        try {
            val ifaces = java.net.NetworkInterface.getNetworkInterfaces()
            for (iface in ifaces) {
                if (!iface.isUp || iface.isLoopback) continue
                for (addr in iface.inetAddresses) {
                    if (addr.isLoopbackAddress) continue
                    if (addr is java.net.Inet4Address && addr.isSiteLocalAddress) {
                        return addr.hostAddress
                    }
                }
            }
        } catch (_: Throwable) {
        }
        return null
    }

    private fun canPinWidgets(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            android.appwidget.AppWidgetManager.getInstance(applicationContext)
                .isRequestPinAppWidgetSupported

    /**
     * Run a suspend CloudStream call off the main thread, return JSON to Flutter.
     *
     * The calls that name a source load the saved source list first
     * (`ensureLoaded`, once): a widget or notification tap can open a title
     * before the app has asked for that list, and the source then read as
     * "unavailable" although it was installed.
     */
    private fun csAsync(result: MethodChannel.Result, block: suspend () -> String) {
        cloudstreamScope.launch {
            val out = try { block() } catch (t: Throwable) { null }
            withContext(Dispatchers.Main) {
                if (out != null) result.success(out)
                else result.error("cs_error", "CloudStream call failed", null)
            }
        }
    }

    private fun openNotificationSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else {
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                )
            }
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openAppSettings(): Boolean {
        return try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openDefaultLinksSettings(): Boolean {
        val pkgUri = Uri.parse("package:$packageName")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val intent = Intent(
                    Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS,
                    pkgUri
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return try {
            val fallback = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                pkgUri
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(fallback)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun getMusicVolume(): Double {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val current = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        return current.toDouble() / max.toDouble()
    }

    private fun setMusicVolume(value: Double) {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val level = (value.coerceIn(0.0, 1.0) * max).roundToInt().coerceIn(0, max)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, level, 0)
    }

    // The window override is the truth once the player has set one. Before
    // that, the system level is only a guess: its range is 0..255 on most
    // phones but not all, and under auto-brightness it is stale.
    private fun getWindowBrightness(): Double {
        val windowValue = window.attributes.screenBrightness
        if (windowValue >= 0f) return windowValue.toDouble().coerceIn(0.0, 1.0)
        return try {
            val auto = Settings.System.getInt(
                contentResolver,
                Settings.System.SCREEN_BRIGHTNESS_MODE
            ) == Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC
            val raw = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS)
            if (auto || raw !in 0..255) 0.5 else (raw / 255.0).coerceIn(0.05, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun setWindowBrightness(value: Double) {
        runOnUiThread {
            val attrs = window.attributes
            attrs.screenBrightness = value.coerceIn(0.01, 1.0).toFloat()
            window.attributes = attrs
        }
    }

    private fun resetWindowBrightness() {
        runOnUiThread {
            val attrs = window.attributes
            attrs.screenBrightness = -1f
            window.attributes = attrs
        }
    }

    /**
     * The volumes downloads may be kept on, as JSON.
     *
     * `getExternalFilesDirs` returns the app's own directory on every mounted
     * volume: index 0 is the built-in "external" storage (which on a modern
     * phone is the same physical chip as internal), and anything after it is a
     * real SD card. Both are writable with no permission at all and are wiped
     * on uninstall, which is the correct lifetime for an offline library.
     *
     * `filesDir` is listed first and marked as the default: it is the only one
     * that can never be unmounted, and it is where every existing install
     * already keeps its downloads.
     */
    private fun describeVolumes(): String {
        val out = org.json.JSONArray()
        val seen = HashSet<String>()

        fun add(dir: java.io.File?, id: String, label: String, removable: Boolean, isDefault: Boolean) {
            if (dir == null) return
            if (!dir.exists() && !dir.mkdirs()) return
            if (!seen.add(dir.absolutePath)) return
            out.put(
                org.json.JSONObject()
                    .put("id", id)
                    .put("path", dir.absolutePath)
                    .put("label", label)
                    .put("freeBytes", dir.usableSpace)
                    .put("totalBytes", dir.totalSpace)
                    .put("removable", removable)
                    .put("isDefault", isDefault)
            )
        }

        add(filesDir, "app", "internal", removable = false, isDefault = true)

        val external = getExternalFilesDirs(null)
        for ((index, dir) in external.withIndex()) {
            if (dir == null) continue
            val removable = try {
                android.os.Environment.isExternalStorageRemovable(dir)
            } catch (_: Exception) {
                index > 0
            }
            add(
                dir,
                if (index == 0) "external" else "sdcard_$index",
                if (removable) "sdcard" else "external",
                removable = removable,
                isDefault = false
            )
        }
        return out.toString()
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (notificationPermissionResult != null) {
            result.success(false)
            return
        }
        notificationPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_NOTIFICATIONS
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_NOTIFICATIONS) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        notificationPermissionResult?.success(granted)
        notificationPermissionResult = null
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun applyPipActions(
        isPlaying: Boolean,
        hasPrev: Boolean,
        hasNext: Boolean,
        seekSeconds: Int
    ) {
        fun label(key: String, fallback: String) = pipLabels[key]?.takeIf { it.isNotBlank() } ?: fallback
        val actions = mutableListOf<RemoteAction>()
        // Most windows take three; the episode buttons only when there is room.
        val room = maxNumPictureInPictureActions
        val showPrev = hasPrev && room >= 5
        val showNext = hasNext && room >= 4
        if (showPrev) {
            val t = label("prev", "Previous")
            actions.add(makeAction(R.drawable.ic_pip_prev, t, t, ACTION_PREV, REQ_PREV))
        }
        val rewind = label("rewind", "Rewind ${seekSeconds}s")
        actions.add(
            makeAction(replayIcon(seekSeconds), rewind, rewind, ACTION_REWIND, REQ_REWIND)
        )
        val playPause = if (isPlaying) label("pause", "Pause") else label("play", "Play")
        actions.add(
            makeAction(
                if (isPlaying) R.drawable.ic_pip_pause else R.drawable.ic_pip_play,
                playPause,
                playPause,
                ACTION_PLAY_PAUSE,
                REQ_PLAY_PAUSE
            )
        )
        val forward = label("forward", "Forward ${seekSeconds}s")
        actions.add(
            makeAction(forwardIcon(seekSeconds), forward, forward, ACTION_FORWARD, REQ_FORWARD)
        )
        if (showNext) {
            val t = label("next", "Next")
            actions.add(makeAction(R.drawable.ic_pip_next, t, t, ACTION_NEXT, REQ_NEXT))
        }
        pipActions = actions
        applyPipParams()
    }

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

    @RequiresApi(Build.VERSION_CODES.O)
    /** Takes the video's shape and its place on screen off a channel call, if
     * that call carries them. Both `setAutoPip` and the PiP button's own
     * `enterPip` send the same three arguments, so they read them the same
     * way; a call that omits one leaves the last known value alone rather than
     * resetting it, because a missing argument means "unchanged", not "16:9 in
     * no particular corner" — `setAutoPip {enabled: false}` carries no shape
     * and used to wipe both.
     */
    private fun readPipShape(call: MethodCall) {
        val num = call.argument<Number>("numerator")?.toInt() ?: 0
        val den = call.argument<Number>("denominator")?.toInt() ?: 0
        if (num > 0 && den > 0) pipAspect = Rational(num, den)
        call.argument<List<Number>>("sourceRect")
            ?.takeIf { it.size == 4 }
            ?.let {
                pipSourceRect =
                    Rect(it[0].toInt(), it[1].toInt(), it[2].toInt(), it[3].toInt())
            }
    }

    private fun buildPipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setActions(pipActions)
            .setAspectRatio(pipAspect)
        pipSourceRect?.let { builder.setSourceRectHint(it) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoPip)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun applyPipParams() {
        try {
            setPictureInPictureParams(buildPipParams())
        } catch (_: Exception) {
            // Activity may not be in a state to receive PiP params yet
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!autoPip || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        if (isInPictureInPictureMode) return
        try {
            enterPictureInPictureMode(buildPipParams())
        } catch (_: Exception) {
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        if (isInPictureInPictureMode) {
            pipExitPending = false
            sendPipMode(inPip = true, dismissed = false)
            return
        }
        // Closed with its X, the activity is already stopped (12+) or about
        // to be (older: onStop follows). Expanded, it resumes instead.
        val stopped = !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        if (stopped || isFinishing) {
            sendPipMode(inPip = false, dismissed = true)
        } else {
            pipExitPending = true
            sendPipMode(inPip = false, dismissed = false)
        }
    }

    override fun onResume() {
        super.onResume()
        pipExitPending = false
    }

    override fun onStop() {
        super.onStop()
        if (pipExitPending) {
            pipExitPending = false
            sendPipMode(inPip = false, dismissed = true)
        }
    }

    private fun sendPipMode(inPip: Boolean, dismissed: Boolean) {
        methodChannel?.invokeMethod(
            "onPipModeChanged",
            mapOf("inPip" to inPip, "dismissed" to dismissed)
        )
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun makeAction(
        iconRes: Int,
        title: String,
        contentDesc: String,
        actionId: String,
        requestCode: Int
    ): RemoteAction {
        val intent = Intent(actionBroadcastName)
            .setPackage(packageName)
            .putExtra(actionExtraId, actionId)
        val flags =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            else
                PendingIntent.FLAG_UPDATE_CURRENT
        val pending = PendingIntent.getBroadcast(this, requestCode, intent, flags)
        val icon = Icon.createWithResource(this, iconRes)
        return RemoteAction(icon, title, contentDesc, pending)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Before super: installed with the first plugin, the tracking missed
        // this activity's onResume and plugins were told there was no screen.
        CloudStreamApp.install(applicationContext)
        super.onCreate(savedInstanceState)
        registerPipReceiver()
        // Cold start via "Open with Sozo". Parked rather than pushed: the Flutter
        // side isn't listening yet, so it pulls this on first frame.
        pendingRepoFile = RepoFileIntent.extract(applicationContext, intent)
        pendingWidgetAction = HomeWidgets.actionOf(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // singleTop, so a second "Open with Sozo" while running lands here.
        setIntent(intent)
        RepoFileIntent.extract(applicationContext, intent)?.let { payload ->
            pendingRepoFile = payload
            repoFileChannel?.invokeMethod("openRepoFile", payload)
        }
        // A widget tap while the app is alive goes straight to Dart; parked
        // only when nothing is listening yet.
        HomeWidgets.actionOf(intent)?.let { action ->
            val channel = homeWidgetChannel
            if (channel != null) channel.invokeMethod("action", action) else pendingWidgetAction = action
        }
    }

    /**
     * The one audio-focus helper, built on first use.
     *
     * It used to be created only by the player page's `attach`, which meant
     * the three other things on a phone that make sound — the Shorts feed, the
     * hero trailer and the quiz clips — asked for focus and were answered with
     * "granted" by a helper that did not exist, so they played straight over
     * whatever music was going and survived an incoming call.
     */
    private fun audioFocusHelper(): AudioFocusHelper =
        audioFocus ?: AudioFocusHelper(applicationContext) { event ->
            runOnUiThread { playerSystemChannel?.invokeMethod("audioFocus", event) }
        }.also { audioFocus = it }

    private fun registerPipReceiver() {
        if (pipReceiver != null) return
        pipReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != actionBroadcastName) return
                val actionId = intent.getStringExtra(actionExtraId) ?: return
                methodChannel?.invokeMethod("onPipAction", actionId)
            }
        }
        val filter = IntentFilter(actionBroadcastName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(pipReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(pipReceiver, filter)
        }
    }

    /**
     * The engine is going away before the activity does when Flutter tears it
     * down or hands it on, and every handler registered in
     * [configureFlutterEngine] closes over this activity. Left attached, a late
     * call from Dart would run against an activity that is on its way out, and
     * the engine would hold this instance alive to do it.
     */
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        platformChannel?.setMethodCallHandler(null)
        platformChannel = null
        downloadChannel?.setMethodCallHandler(null)
        downloadChannel = null
        systemControlsChannel?.setMethodCallHandler(null)
        systemControlsChannel = null
        deeplinkSettingsChannel?.setMethodCallHandler(null)
        deeplinkSettingsChannel = null
        playerSystemChannel?.setMethodCallHandler(null)
        playerSystemChannel = null
        cloudstreamChannel?.setMethodCallHandler(null)
        cloudstreamChannel = null
        previewChannel?.setMethodCallHandler(null)
        previewChannel = null
        tilesChannel?.setMethodCallHandler(null)
        tilesChannel = null
        aniyomiChannel?.setMethodCallHandler(null)
        aniyomiChannel = null
        mangaChannel?.setMethodCallHandler(null)
        mangaChannel = null
        bridgeChannel?.setMethodCallHandler(null)
        bridgeChannel = null
        repoFileChannel?.setMethodCallHandler(null)
        repoFileChannel = null
        homeWidgetChannel?.setMethodCallHandler(null)
        homeWidgetChannel = null
        drmPlayerHost?.dispose()
        drmPlayerHost = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        super.onDestroy()
        // The torrent server itself is deliberately left running: the Go fork
        // exists because its shutdown paths crash the process, and the activity
        // being destroyed does not mean playback is over (PiP, rotation).
        // Only the channel is detached.
        TorrentServerBridge.dispose()
        glassPower?.detach()
        glassPower = null
        // Unlike the torrent server, these must go: a decoder and a DRM session
        // left open outlive the texture they were drawing into, and on devices
        // with one secure decoder that is the next playback failing to start.
        drmPlayerHost?.dispose()
        drmPlayerHost = null
        audioFocus?.release()
        audioFocus = null
        playerSystemAttached = false
        PlayerService.hide(applicationContext)
        mediaSession?.dispose()
        mediaSession = null
        // Nothing in flight may outlive the activity it reads fields off: a
        // preview frame or a tile decode that finishes after this point would
        // hand its result to a dead channel and keep this instance alive until
        // it did. The download scope is deliberately NOT cancelled — its only
        // user is the export copy, which is gigabytes long and must survive
        // the activity being rebuilt on a rotation.
        cloudstreamScope.cancel()
        try { bridgeServer?.stop() } catch (_: Throwable) {}
        bridgeServer = null
        pipReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
            pipReceiver = null
        }
    }

    /**
     * The picker's language row, as the call carried it.
     *
     * Passed per call rather than stored on the Android side: it lives in Hive
     * and changes from a chip tap, and a second copy in SharedPreferences is a
     * second thing to keep in sync for no benefit. An absent or empty list is
     * the no-preference default and collapses exactly as this always did.
     */
    private fun MethodCall.langs(): List<String> =
        argument<List<*>>("languages")?.mapNotNull { it?.toString() } ?: emptyList()
}
