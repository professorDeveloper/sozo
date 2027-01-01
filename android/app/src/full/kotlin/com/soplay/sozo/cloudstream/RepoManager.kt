package com.soplay.sozo.cloudstream

import android.content.Context
import android.util.Log
import com.soplay.sozo.ExtensionDns
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.URL
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

/**
 * Downloads CloudStream repos and feeds the `.cs3` files to [PluginHost].
 *
 * Accepts:
 *   - a direct `repo.json` URL  ( {name, pluginLists:[plugins.json url, ...]} )
 *   - a direct `plugins.json` URL ( [ {name, internalName, url(.cs3), version, ...} ] )
 *   - a CloudStream shortcode (resolved via l.cloudstream.app → repo url)
 *
 * `.cs3` files are cached under filesDir/cs3/<internalName>@<version>.cs3 so a
 * version bump re-downloads. This is the Android-only feature backing the
 * `soplay/cloudstream` MethodChannel. Runtime testing happens on device.
 */
class RepoManager(private val context: Context, private val host: PluginHost) {

    companion object {
        private const val TAG = "CloudStreamRepo"
        private const val UA =
            "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36"
    }

    private val cs3Dir: File = File(context.filesDir, "cs3").apply { mkdirs() }
    private val prefs = context.getSharedPreferences("cloudstream", Context.MODE_PRIVATE)
    @Volatile private var ensured = false

    // Guards every read-modify-write of the repos/meta/names prefs. Installs run
    // concurrently (two taps on the plugins page), and the later save used to
    // drop the earlier plugin. Never held across network calls.
    private val prefsLock = Any()

    // Through ExtensionDns so the DNS setting covers downloads, not only the
    // plugins' own requests. Also follows http -> https redirects, which
    // HttpURLConnection does not.
    private val http: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .dns(ExtensionDns.dns)
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .build()
    }

    private class HttpStatus(val code: Int) : IOException("HTTP $code")

    private fun savedRepos(): MutableList<String> {
        val raw = prefs.getString("repos", "[]") ?: "[]"
        return try {
            val arr = JSONArray(raw); MutableList(arr.length()) { arr.getString(it) }
        } catch (_: Throwable) { mutableListOf() }
    }

    private fun persist(repos: List<String>) {
        prefs.edit().putString("repos", JSONArray(repos).toString()).apply()
    }

    // Persisted provider metadata per repo: { repoInput: [{provider,icon,internalName,cs3Path,lang}] }
    private fun loadMeta(): JSONObject =
        try { JSONObject(prefs.getString("meta", "{}") ?: "{}") } catch (_: Throwable) { JSONObject() }

    private fun saveMeta(o: JSONObject) {
        prefs.edit().putString("meta", o.toString()).apply()
    }

    /**
     * Make saved repos' providers available — WITHOUT loading every .cs3.
     * We only register cached metadata (name/icon/path); each plugin is loaded
     * lazily on first use. Falls back to a full load for repos saved before
     * metadata existed.
     */
    // Synchronized: a source call that arrives first (a widget or notification
    // tap, before the source list has loaded) now loads it too, and a second
    // caller must wait for the registry rather than see `ensured` early.
    @Synchronized
    fun ensureLoaded() {
        if (ensured) return
        ensured = true
        val meta = loadMeta()
        val names = loadNames()
        for (repo in savedRepos()) {
            val repoName = names.optString(repo).ifEmpty { fallbackName(repo) }
            val entries = meta.optJSONArray(repo)
            if (entries == null) {
                // Legacy repo without metadata → load once (also persists metadata).
                try { addRepoInternal(repo) } catch (t: Throwable) { Log.e(TAG, "ensureLoaded $repo: ${t.message}") }
                continue
            }
            for (i in 0 until entries.length()) {
                val e = entries.optJSONObject(i) ?: continue
                host.registerMeta(
                    e.optString("provider"),
                    e.optString("icon").ifEmpty { null },
                    e.optString("internalName"),
                    e.optString("cs3Path"),
                    repoName,
                    // Absent for repos installed before the field existed. They
                    // pick it up on the next repo update rather than being
                    // force-reinstalled: a missing language filters nothing out
                    // (see langMatches), so the cost of waiting is zero.
                    e.optString("lang"),
                    e.optBoolean("nsfw", false),
                )
                host.markAnime(e.optString("provider"), e.optBoolean("anime", false))
            }
        }
    }

    /**
     * Which plugins are installed from which repo: `{repoUrl: [internalName]}`.
     * Read from saved metadata, no network — a backup takes it so a restore can
     * reinstall exactly these rather than every plugin each repo offers.
     */
    fun installedPluginsJson(): String {
        val meta = loadMeta()
        val out = JSONObject()
        for (repo in savedRepos()) {
            val names = LinkedHashSet<String>()
            meta.optJSONArray(repo)?.let { arr ->
                for (i in 0 until arr.length()) {
                    val n = arr.optJSONObject(i)?.optString("internalName").orEmpty()
                    if (n.isNotEmpty()) names.add(n)
                }
            }
            out.put(repo, JSONArray(names.toList()))
        }
        return out.toString()
    }

    fun listReposJson(): String {
        val names = loadNames()
        val arr = JSONArray()
        for (r in savedRepos()) {
            arr.put(JSONObject().apply {
                put("url", r)
                put("name", names.optString(r).ifEmpty { fallbackName(r) })
            })
        }
        return arr.toString()
    }

    fun removeRepo(input: String): String = synchronized(prefsLock) {
        val key = input.trim()
        val meta = loadMeta()
        val entries = meta.optJSONArray(key)
        if (entries != null) {
            val providers = (0 until entries.length())
                .mapNotNull { entries.optJSONObject(it)?.optString("provider") }
                .filter { it.isNotEmpty() }
            host.removeProviders(providers)
            meta.remove(key); saveMeta(meta)
        }
        // Delete the .cs3 files as well, not just the bookkeeping.
        //
        // removeRepo only cleared prefs, so "remove the repo and add it again" —
        // the remedy the load failure itself suggests — re-read the very same
        // file off disk and failed the same way.
        if (entries != null) {
            for (i in 0 until entries.length()) {
                val stem = entries.optJSONObject(i)?.optString("internalName")
                    ?.takeIf { it.isNotEmpty() }
                    ?.let { safeFileStem(it) }
                    ?: continue
                cs3Dir.listFiles()?.forEach { f ->
                    if (f.name.startsWith("$stem@")) f.delete()
                }
            }
        }
        val names = loadNames(); names.remove(key); saveNames(names)
        val repos = savedRepos()
        repos.remove(key)
        persist(repos)
        JSONObject().apply { put("repos", JSONArray(repos)) }.toString()
    }

    /**
     * Runs [block] up to three times. One dropped connection or DNS hiccup on
     * a phone used to fail the plugin outright, and "Install all" makes
     * hundreds of requests in a row. A 4xx other than 408/429 is final.
     */
    private fun <T> retrying(what: String, block: () -> T): T {
        var last: Throwable? = null
        for (attempt in 0 until 3) {
            if (attempt > 0) Thread.sleep(if (attempt == 1) 1000L else 3000L)
            try {
                return block()
            } catch (e: HttpStatus) {
                last = e
                if (e.code in 400..499 && e.code != 408 && e.code != 429) break
            } catch (e: IOException) {
                last = e
            }
            Log.w(TAG, "$what: attempt ${attempt + 1} failed: ${last?.message}")
        }
        throw last ?: IOException("$what failed")
    }

    private fun request(url: String) =
        Request.Builder().url(url).header("User-Agent", UA).build()

    private fun httpGetOrThrow(url: String): String = retrying("GET $url") {
        http.newCall(request(url)).execute().use { resp ->
            if (!resp.isSuccessful) throw HttpStatus(resp.code)
            resp.body?.string() ?: throw IOException("empty body")
        }
    }

    /** Repos may list plugin files and plugin lists relative to themselves. */
    private fun resolve(base: String, ref: String): String = try {
        URL(URL(base), ref.trim()).toString()
    } catch (_: Throwable) { ref.trim() }

    private data class RepoInfo(
        val name: String?, val pluginListUrls: List<String>, val error: String? = null,
    )

    /** repo.json {name, pluginLists:[...]} OR a direct plugins.json array. */
    private fun fetchRepo(repoUrl: String): RepoInfo {
        val body = try { httpGetOrThrow(repoUrl) } catch (t: Throwable) {
            Log.e(TAG, "GET $repoUrl failed: ${t.message}")
            return RepoInfo(null, emptyList(), "Could not reach the repository (${t.message})")
        }
        val trimmed = body.trimStart()
        if (trimmed.startsWith("[")) return RepoInfo(null, listOf(repoUrl)) // direct plugins.json
        return try {
            val o = JSONObject(body)
            val name = o.optString("name").ifEmpty { null }
            val arr = o.optJSONArray("pluginLists")
            val urls = if (arr != null) {
                (0 until arr.length()).map { resolve(repoUrl, arr.getString(it)) }
            } else emptyList()
            RepoInfo(name, urls)
        } catch (t: Throwable) {
            Log.e(TAG, "parse repo.json failed: ${t.message}")
            RepoInfo(null, emptyList(), "The repository file is not valid JSON")
        }
    }

    // Persisted display names: { repoInput: "Repo Name" }
    private fun loadNames(): JSONObject =
        try { JSONObject(prefs.getString("names", "{}") ?: "{}") } catch (_: Throwable) { JSONObject() }
    private fun saveNames(o: JSONObject) { prefs.edit().putString("names", o.toString()).apply() }

    /**
     * The on-disk name for a plugin. `internalName` comes from the repo's
     * `plugins.json`, so it is remote input: a value like `../../shared_prefs/x`
     * would otherwise write the download outside `cs3/`. Real plugin names are
     * plain identifiers and come through unchanged, so existing caches still hit.
     */
    private fun safeFileStem(internalName: String): String =
        internalName.replace(Regex("[^A-Za-z0-9._-]"), "_")
            .trimStart('.')
            .ifEmpty { "plugin" }

    private class Download(val file: File?, val error: String? = null)

    /**
     * Whether [f] is a whole plugin: a zip holding the manifest and the dex.
     * A captive portal, an ISP block page or a cut-off transfer all arrive as
     * a non-empty file that only failed later, in the class loader.
     */
    private fun isPluginFile(f: File): Boolean = try {
        f.length() > 0 && ZipFile(f).use {
            it.getEntry("manifest.json") != null && it.getEntry("classes.dex") != null
        }
    } catch (_: Throwable) { false }

    private fun downloadCs3(
        internalName: String, version: Int, url: String, keepOlder: Boolean = false,
    ): Download {
        val stem = safeFileStem(internalName)
        val file = File(cs3Dir, "$stem@$version.cs3")
        if (file.exists()) {
            if (isPluginFile(file)) return Download(file)
            // A bad copy cached by an older build would otherwise be reused forever.
            Log.w(TAG, "discarding unreadable cached ${file.name}")
            file.setWritable(true); file.delete()
        }
        val part = File(cs3Dir, "${file.name}.part")
        return try {
            retrying("cs3 $url") {
                part.delete()
                http.newCall(request(url)).execute().use { resp ->
                    if (!resp.isSuccessful) throw HttpStatus(resp.code)
                    val body = resp.body ?: throw IOException("empty body")
                    body.byteStream().use { input ->
                        java.io.FileOutputStream(part).use { input.copyTo(it) }
                    }
                }
                if (!isPluginFile(part)) throw IOException("not a CloudStream plugin file")
            }
            file.delete()
            if (!part.renameTo(file)) throw IOException("could not save the plugin file")
            if (!keepOlder) dropOlder(file, internalName)
            Download(file)
        } catch (t: Throwable) {
            part.delete()
            Log.e(TAG, "download cs3 $url failed: ${t.message}")
            Download(null, "Download failed: ${t.message ?: t.javaClass.simpleName}")
        }
    }

    /** Drops a plugin file the host could not load, so the next try fetches it again. */
    private fun dropOlder(file: File, internalName: String) {
        val stem = safeFileStem(internalName)
        cs3Dir.listFiles()?.forEach { f ->
            if (f.name.startsWith("$stem@") && f.name != file.name) f.delete()
        }
    }

    private fun discardIfFailed(file: File, internalName: String) {
        if (host.lastError(internalName) == null) return
        file.setWritable(true); file.delete()
    }

    /**
     * Add a repo (url or shortcode): download all plugins, load them, and return
     * the registered provider names. Synchronous network — call off the main thread.
     */
    fun addRepo(input: String, progress: ((Int, Int) -> Unit)? = null): JSONObject {
        val result = addRepoInternal(input, progress)
        if (result.optInt("pluginCount") > 0) synchronized(prefsLock) {
            val repos = savedRepos()
            val v = input.trim()
            if (!repos.contains(v)) { repos.add(v); persist(repos) }
        }
        return result
    }

    private fun fallbackName(url: String): String {
        val gh = Regex("github(?:usercontent)?\\.com/([^/]+)/([^/]+)").find(url)
        if (gh != null) return "${gh.groupValues[1]}/${gh.groupValues[2]}"
        return try { java.net.URL(url).host ?: url } catch (_: Throwable) { url }
    }

    private data class PluginRef(
        val url: String, val internalName: String, val version: Int, val iconUrl: String?,
        /** The repo's own `language` tag for this plugin; "" when it omits one. */
        val lang: String = "",
        /** Whether the repo lists the plugin under CloudStream's NSFW type. */
        val nsfw: Boolean = false,
        /** Whether it is an anime source: Anime, AnimeMovie or OVA among its types. */
        val anime: Boolean = false,
    )

    private fun isAnime(p: JSONObject): Boolean {
        val types = p.optJSONArray("tvTypes") ?: return false
        for (i in 0 until types.length()) {
            when (types.optString(i)) { "Anime", "AnimeMovie", "OVA" -> return true }
        }
        return false
    }

    /**
     * Whether a plugins.json entry is adult: CloudStream has no flag of its
     * own for it, only an `NSFW` among the plugin's `tvTypes`. Read from the
     * list rather than the loaded plugin for the language's reason — the
     * provider list is built without loading one.
     */
    private fun isNsfw(p: JSONObject): Boolean {
        val types = p.optJSONArray("tvTypes") ?: return false
        for (i in 0 until types.length()) {
            if (types.optString(i).equals("NSFW", ignoreCase = true)) return true
        }
        return false
    }

    private data class Listing(
        val info: RepoInfo,
        /** Every plugin entry across the repo's lists, in order, with its raw JSON. */
        val plugins: List<Pair<PluginRef, JSONObject>>,
        val error: String?,
    )

    private fun listing(repoUrl: String): Listing {
        val info = fetchRepo(repoUrl)
        val out = ArrayList<Pair<PluginRef, JSONObject>>()
        var error = info.error
        for (listUrl in info.pluginListUrls) {
            val body = try { httpGetOrThrow(listUrl) } catch (t: Throwable) {
                Log.e(TAG, "GET $listUrl failed: ${t.message}")
                error = "Could not load the plugin list (${t.message})"
                continue
            }
            val plugins = try { JSONArray(body) } catch (_: Throwable) {
                error = "The plugin list is not valid JSON"
                continue
            }
            for (i in 0 until plugins.length()) {
                val p = plugins.optJSONObject(i) ?: continue
                val url = p.optString("url").ifEmpty { continue }
                val internalName = p.optString("internalName").ifEmpty { p.optString("name", "plugin$i") }
                val version = if (p.has("version")) p.optInt("version") else 0
                out.add(PluginRef(
                    resolve(listUrl, url), internalName, version,
                    p.optString("iconUrl").ifEmpty { null },
                    p.optString("language"), isNsfw(p), isAnime(p),
                ) to p)
            }
        }
        return Listing(info, out, if (out.isEmpty()) error else null)
    }

    // "Install all" calls installPlugin once per plugin; refetching repo.json
    // and plugins.json each time tripled the requests that could fail.
    private val listingCache = HashMap<String, Pair<Long, Listing>>()

    private fun cachedListing(repoUrl: String): Listing {
        val now = System.currentTimeMillis()
        synchronized(listingCache) {
            listingCache[repoUrl]?.let { (at, l) -> if (now - at < 120_000L) return l }
        }
        val fresh = listing(repoUrl)
        if (fresh.plugins.isNotEmpty()) synchronized(listingCache) { listingCache[repoUrl] = now to fresh }
        return fresh
    }

    private fun metaEntry(ref: PluginRef, provider: String, file: File) = JSONObject().apply {
        put("provider", provider)
        if (ref.iconUrl != null) put("icon", ref.iconUrl)
        put("internalName", ref.internalName)
        put("cs3Path", file.absolutePath)
        if (ref.lang.isNotEmpty()) put("lang", ref.lang)
        if (ref.nsfw) put("nsfw", true)
        if (ref.anime) put("anime", true)
    }

    private fun addRepoInternal(input: String, progress: ((Int, Int) -> Unit)? = null): JSONObject {
        val repoUrl = input.trim()
        val listing = listing(repoUrl)
        val info = listing.info
        val providers = JSONArray()
        val metaEntries = JSONArray()
        val failed = JSONObject()
        var pluginCount = 0

        val all = listing.plugins.map { it.first }
        val total = all.size
        val repoName = info.name ?: fallbackName(repoUrl)
        progress?.invoke(0, total)
        for ((index, ref) in all.withIndex()) {
            val dl = downloadCs3(ref.internalName, ref.version, ref.url)
            val file = dl.file
            if (file == null) {
                failed.put(ref.internalName, dl.error)
            } else {
                val names = host.loadCs3(file, ref.internalName, ref.iconUrl, repoName, ref.lang, ref.nsfw)
                val loadError = host.lastError(ref.internalName)
                if (loadError != null) {
                    failed.put(ref.internalName, loadError)
                    discardIfFailed(file, ref.internalName)
                } else {
                    pluginCount++
                }
                names.forEach { name ->
                    providers.put(name)
                    host.markAnime(name, ref.anime)
                    metaEntries.put(metaEntry(ref, name, file))
                }
            }
            progress?.invoke(index + 1, total)
        }
        synchronized(prefsLock) {
            val meta = loadMeta(); meta.put(repoUrl, metaEntries); saveMeta(meta)
            if (pluginCount > 0) {
                val names = loadNames(); names.put(repoUrl, repoName); saveNames(names)
            }
        }
        Log.i(TAG, "addRepo($repoUrl): $pluginCount plugins, providers=$providers, failed=$failed")
        return JSONObject().apply {
            put("repo", repoUrl); put("pluginCount", pluginCount); put("providers", providers)
            if (failed.length() > 0) put("failed", failed)
            if (pluginCount == 0) (listing.error ?: failed.keys().asSequence().firstOrNull()?.let { failed.optString(it) })
                ?.let { put("error", it) }
        }
    }

    /**
     * List every plugin advertised by a repo WITHOUT downloading anything, each
     * flagged with whether it is currently installed. Lets the user pick only the
     * plugins they want instead of installing the whole repo. Network — off-main.
     */
    fun listRepoPluginsJson(input: String): String {
        val repoUrl = input.trim()
        // Fresh, and it seeds the cache "Install all" is about to read.
        val listing = listing(repoUrl)
        if (listing.plugins.isNotEmpty()) synchronized(listingCache) {
            listingCache[repoUrl] = System.currentTimeMillis() to listing
        }
        val repoName = listing.info.name ?: fallbackName(repoUrl)
        val installed = HashSet<String>()
        loadMeta().optJSONArray(repoUrl)?.let { arr ->
            for (i in 0 until arr.length()) {
                val n = arr.optJSONObject(i)?.optString("internalName").orEmpty()
                if (n.isNotEmpty()) installed.add(n)
            }
        }
        val out = JSONArray()
        val seen = HashSet<String>()
        for ((ref, p) in listing.plugins) {
            if (!seen.add(ref.internalName)) continue
            out.put(JSONObject().apply {
                put("internalName", ref.internalName)
                put("name", p.optString("name").ifEmpty { ref.internalName })
                put("version", ref.version)
                put("iconUrl", p.optString("iconUrl"))
                put("description", p.optString("description"))
                put("language", p.optString("language"))
                put("tvTypes", p.optJSONArray("tvTypes") ?: JSONArray())
                put("installed", installed.contains(ref.internalName))
            })
        }
        return JSONObject().apply {
            put("repo", repoUrl)
            put("name", repoName)
            put("plugins", out)
            listing.error?.let { put("error", it) }
        }.toString()
    }

    /**
     * Install a single plugin from a repo by its internalName. Saves the repo and
     * merges the plugin's providers into metadata. Network — call off-main.
     *
     * `pluginCount` is 1 only when the plugin both downloaded and loaded; any
     * other outcome carries an `error` the screen can show.
     */
    fun installPlugin(
        input: String,
        internalName: String,
        progress: ((Int, Int) -> Unit)? = null,
    ): JSONObject {
        val repoUrl = input.trim()
        fun failure(msg: String) = JSONObject().apply {
            put("pluginCount", 0); put("providers", JSONArray()); put("error", msg)
        }
        var listing = cachedListing(repoUrl)
        var ref = listing.plugins.firstOrNull { it.first.internalName == internalName }?.first
        if (ref == null && listing.plugins.isNotEmpty()) {
            // The cached list may predate an upstream change.
            synchronized(listingCache) { listingCache.remove(repoUrl) }
            listing = cachedListing(repoUrl)
            ref = listing.plugins.firstOrNull { it.first.internalName == internalName }?.first
        }
        val r = ref ?: return failure(listing.error ?: "$internalName is no longer in this repository")
        val repoName = listing.info.name ?: fallbackName(repoUrl)

        progress?.invoke(0, 1)
        val dl = downloadCs3(r.internalName, r.version, r.url)
        val file = dl.file ?: run {
            progress?.invoke(1, 1)
            return failure(dl.error ?: "Download failed")
        }
        val providers = JSONArray()
        host.loadCs3(file, r.internalName, r.iconUrl, repoName, r.lang, r.nsfw).forEach {
            providers.put(it)
            host.markAnime(it, r.anime)
        }
        progress?.invoke(1, 1)
        host.lastError(r.internalName)?.let { err ->
            discardIfFailed(file, r.internalName)
            Log.w(TAG, "installPlugin($internalName): $err")
            return failure(err)
        }
        synchronized(prefsLock) {
            val meta = loadMeta()
            val existing = meta.optJSONArray(repoUrl) ?: JSONArray()
            val merged = JSONArray()
            for (i in 0 until existing.length()) {
                val e = existing.optJSONObject(i) ?: continue
                if (e.optString("internalName") != r.internalName) merged.put(e)
            }
            for (i in 0 until providers.length()) merged.put(metaEntry(r, providers.getString(i), file))
            meta.put(repoUrl, merged); saveMeta(meta)
            val repos = savedRepos()
            if (!repos.contains(repoUrl)) { repos.add(repoUrl); persist(repos) }
            val names = loadNames(); names.put(repoUrl, repoName); saveNames(names)
        }
        Log.i(TAG, "installPlugin($internalName): providers=$providers")
        return JSONObject().apply {
            put("pluginCount", 1)
            put("providers", providers)
        }
    }

    /** Uninstall a single plugin (by internalName): drop its providers, delete the
     *  cached .cs3, and prune metadata. Removes the repo entirely if it becomes
     *  empty so it disappears from the installed-sources list. */
    fun uninstallPlugin(input: String, internalName: String): JSONObject = synchronized(prefsLock) {
        val repoUrl = input.trim()
        val meta = loadMeta()
        val entries = meta.optJSONArray(repoUrl) ?: JSONArray()
        val remaining = JSONArray()
        val removed = ArrayList<String>()
        for (i in 0 until entries.length()) {
            val e = entries.optJSONObject(i) ?: continue
            if (e.optString("internalName") == internalName) {
                e.optString("provider").takeIf { it.isNotEmpty() }?.let { removed.add(it) }
            } else {
                remaining.put(e)
            }
        }
        if (removed.isNotEmpty()) host.removeProviders(removed)
        try {
            val stem = safeFileStem(internalName)
            cs3Dir.listFiles()?.forEach { f -> if (f.name.startsWith("$stem@")) f.delete() }
        } catch (_: Throwable) {}

        val repoEmpty = remaining.length() == 0
        if (repoEmpty) {
            meta.remove(repoUrl); saveMeta(meta)
            val names = loadNames(); names.remove(repoUrl); saveNames(names)
            val repos = savedRepos(); repos.remove(repoUrl); persist(repos)
        } else {
            meta.put(repoUrl, remaining); saveMeta(meta)
        }
        Log.i(TAG, "uninstallPlugin($internalName): removed=$removed repoEmpty=$repoEmpty")
        JSONObject().apply {
            put("ok", true)
            put("removed", JSONArray(removed))
            put("repoEmpty", repoEmpty)
        }
    }

    /**
     * Re-fetch every saved repo and re-download any plugin whose repo version is
     * newer than the installed one (parsed from the cached `@<version>.cs3` name).
     * Updates metadata + reloads the plugin. Returns the updated provider names.
     */
    fun checkUpdates(progress: ((Int, Int) -> Unit)? = null): JSONObject {
        val names = loadNames()
        val updated = JSONArray()
        val repos = savedRepos()
        // Changes found per (repo, provider), applied to a fresh read of the
        // meta at the end: this runs for minutes, and saving the snapshot taken
        // at the start would drop whatever was installed in the meantime.
        val patches = HashMap<Pair<String, String>, Map<String, Any>>()
        val snapshot = loadMeta()
        progress?.invoke(0, repos.size)
        for ((rIndex, repo) in repos.withIndex()) {
            val listing = listing(repo)
            val latest = HashMap<String, PluginRef>()
            for ((ref, _) in listing.plugins) latest[ref.internalName] = ref
            val repoName = names.optString(repo).ifEmpty { listing.info.name ?: fallbackName(repo) }
            val entries = snapshot.optJSONArray(repo)
            if (entries != null) {
                val downloaded = HashMap<String, File?>()
                for (i in 0 until entries.length()) {
                    val e = entries.optJSONObject(i) ?: continue
                    val internalName = e.optString("internalName")
                    val provider = e.optString("provider")
                    val ref = latest[internalName] ?: continue
                    val patch = HashMap<String, Any>()
                    // Every check, not only an update: a plugin installed before
                    // these flags existed would otherwise wait for its next release.
                    patch["nsfw"] = ref.nsfw
                    patch["anime"] = ref.anime
                    host.markAnime(provider, ref.anime)
                    val installedVer = e.optString("cs3Path")
                        .substringAfterLast('@', "").substringBefore(".cs3").toIntOrNull() ?: 0
                    if (ref.version > installedVer) {
                        val file = downloaded.getOrPut(internalName) {
                            // The old file goes only once the new one works.
                            downloadCs3(ref.internalName, ref.version, ref.url, keepOlder = true).file?.takeIf {
                                val works = host.updateCs3(
                                    it, e.optString("cs3Path"), ref.internalName,
                                    ref.iconUrl, repoName, ref.lang, ref.nsfw,
                                )
                                if (works) dropOlder(it, ref.internalName) else it.delete()
                                works
                            }
                        }
                        if (file != null) {
                            patch["cs3Path"] = file.absolutePath
                            if (ref.lang.isNotEmpty()) patch["lang"] = ref.lang
                            updated.put(provider)
                        }
                    }
                    patches[repo to provider] = patch
                }
            }
            progress?.invoke(rIndex + 1, repos.size)
        }
        synchronized(prefsLock) {
            val meta = loadMeta()
            for (repo in meta.keys().asSequence().toList()) {
                val arr = meta.optJSONArray(repo) ?: continue
                for (i in 0 until arr.length()) {
                    val e = arr.optJSONObject(i) ?: continue
                    patches[repo to e.optString("provider")]?.forEach { (k, v) -> e.put(k, v) }
                }
            }
            saveMeta(meta)
        }
        Log.i(TAG, "checkUpdates: ${updated.length()} updated")
        return JSONObject().apply { put("updated", updated); put("count", updated.length()) }
    }
}
