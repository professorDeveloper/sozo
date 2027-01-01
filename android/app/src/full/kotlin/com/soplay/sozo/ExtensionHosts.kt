package com.soplay.sozo

import android.content.Context
import android.content.Intent
import com.lagradost.cloudstream3.CloudStreamApp
import com.lagradost.cloudstream3.network.CloudflareKiller
import com.soplay.sozo.aniyomi.AniyomiHost
import com.soplay.sozo.aniyomi.AniyomiRepoManager
import com.soplay.sozo.cloudstream.PluginHost
import com.soplay.sozo.cloudstream.RepoManager
import com.soplay.sozo.drm.DrmPlayerHost
import com.soplay.sozo.extensions.RepoFileIntent
import com.soplay.sozo.manga.MangaHost
import com.soplay.sozo.manga.MangaRepoManager
import com.soplay.sozo.torrent.TorrentServerBridge
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray

/**
 * Everything that plays sources from outside the app: extensions, torrents, DRM channels and the
 * link to the desktop app. The store build compiles src/store in place of src/full, where this
 * class is empty, so none of it is in that app.
 */
class ExtensionHosts(private val activity: MainActivity) {
    private val applicationContext: Context get() = activity.applicationContext

    // CloudStream plugin host (Android-only feature). Lazy so the runtime only
    // spins up if the feature is used.
    private val cloudstreamChannelName = "soplay/cloudstream"
    private var cloudstreamChannel: MethodChannel? = null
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
    private var drmPlayerHost: DrmPlayerHost? = null
    @Volatile private var pendingRepoFile: String? = null

    /** Before the activity's own onCreate: installed with the first plugin, the tracking missed
     *  its onResume and plugins were told there was no screen. */
    fun beforeCreate() = CloudStreamApp.install(applicationContext)

    /** "Open with Sozo". On a cold start it is only parked: Dart is not listening yet, and asks
     *  for it on its first frame. */
    fun opened(intent: Intent, running: Boolean) {
        val payload = RepoFileIntent.extract(applicationContext, intent) ?: return
        pendingRepoFile = payload
        if (running) repoFileChannel?.invokeMethod("openRepoFile", payload)
    }

    /** What is in force, which is the system's own when the one asked for cannot be built. */
    fun setDns(id: String?) = ExtensionDns.apply(applicationContext, id)

    fun dns() = ExtensionDns.current()

    fun attach(flutterEngine: FlutterEngine) {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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
                            activity.runOnUiThread {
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

        drmPlayerHost = DrmPlayerHost(
            applicationContext,
            flutterEngine.renderer,
            flutterEngine.dartExecutor.binaryMessenger,
        )

        setupBridgeChannel(flutterEngine)
        // Restart the bridge if the user had "share sources to desktop" on.
        if (bridgePrefs().getBoolean("enabled", false)) startBridgeServer()
    }

    fun detach() {
        for (channel in listOf(cloudstreamChannel, aniyomiChannel, mangaChannel, bridgeChannel, repoFileChannel)) {
            channel?.setMethodCallHandler(null)
        }
        cloudstreamChannel = null
        aniyomiChannel = null
        mangaChannel = null
        bridgeChannel = null
        repoFileChannel = null
        drmPlayerHost?.dispose()
        drmPlayerHost = null
    }

    /**
     * The torrent server itself is left running: its shutdown paths crash the process, and the
     * activity going away does not mean playback is over. A decoder and a DRM session must go: on
     * devices with one secure decoder they are the next playback failing to start.
     */
    fun dispose() {
        TorrentServerBridge.dispose()
        drmPlayerHost?.dispose()
        drmPlayerHost = null
        cloudstreamScope.cancel()
        stopBridgeServer()
    }

    private fun bridgePrefs() = applicationContext.getSharedPreferences("sozo_bridge", Context.MODE_PRIVATE)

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
