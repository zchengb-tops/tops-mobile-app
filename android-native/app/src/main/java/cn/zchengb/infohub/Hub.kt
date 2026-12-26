package cn.zchengb.infohub

import android.app.Application
import android.content.Context
import android.util.AtomicFile
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*
import org.json.JSONArray

class Hub(application: Application, val api: Api, storage: String = "infohub") :
    AndroidViewModel(application) {
    constructor(application: Application) : this(application, Api())

    val prefs = application.getSharedPreferences(storage, Context.MODE_PRIVATE)
    private val credentials = Credentials(application, storage)
    private val cache = AtomicFile(File(application.cacheDir, "$storage.news.json"))
    val scope
        get() = viewModelScope

    val account = Account(prefs, credentials, api, scope)
    val feeds = mutableStateMapOf<String, Json>()
    val failures = mutableStateMapOf<String, Boolean>()
    var refreshing by mutableStateOf(false)
    var loaded by mutableStateOf(false)
    var message by mutableStateOf<String?>(null)
    var tab by mutableIntStateOf(0)
    var article by mutableStateOf<String?>(null)
    var editor by mutableStateOf(false)
    var showPlayer by mutableStateOf(false)
    var appearance by mutableStateOf(pref("appearance", "system"))
    var reading by mutableStateOf(pref("reading", "standard"))
    var selected by mutableStateOf("sina")
    var channels by mutableStateOf(emptyList<Channel>())
        private set

    val enabled
        get() = channels.filter { it.enabled && it.supported }

    val predictions = Predictions(api, pref("category", "all"))
    var overviewEvents by mutableStateOf<List<Json>?>(null)
        private set

    var loadingOverviewEvents by mutableStateOf(false)
        private set

    val metals = mutableStateMapOf<String, Metals>()
    val fetchingMetals = mutableStateMapOf<String, Boolean>()
    var update by mutableStateOf<Json?>(null)
    var showUpdate by mutableStateOf(false)
    private var rssRequest = 0
    private var lastRefresh = 0L
    private var started = false
    private var catalogFailed = false

    fun pref(key: String, fallback: String = "") = prefs.getString(key, null) ?: fallback

    fun save(key: String, value: String) {
        prefs.edit().putString(key, value).apply()
    }

    fun open(url: String?) {
        if (editor) return
        val link = url?.web()
        if (link == null) message = "暂无有效链接" else article = link
    }

    fun select(id: String) {
        if (editor) return
        if (enabled.none { it.id == id }) {
            message = "请先在「订阅」中开启此频道"
            return
        }
        selected = id
        account.save("selected", id)
    }

    fun onActive() {
        if (started && loaded && System.currentTimeMillis() - lastRefresh > 600000) refresh()
    }

    fun start() {
        if (started) return
        started = true
        scope.launch {
            try {
                account.restore()
            } catch (_: Exception) {
                message = "无法读取登录状态，请重新登录"
            }
            val cached =
                withContext(Dispatchers.IO) {
                    runCatching { Json(cache.readFully().decodeToString()) }.getOrNull()
                }
            cached?.keys()?.forEach { key -> cached.optJSONObject(key)?.let { feeds[key] = it } }
            activateChannels()
            loaded = true
            refresh(loadCatalog = true)
            checkUpdate(true)
        }
    }

    fun activateChannels() {
        rssRequest++
        feeds.keys.filter { it.startsWith("rss:") }.forEach { feeds.remove(it) }
        failures.keys.filter { it.startsWith("rss:") }.forEach { failures.remove(it) }
        selected = account.local("selected").ifEmpty { "sina" }
        val stored = account.local("channels")
        channels = runCatching { decodeChannels(stored) }.getOrDefault(emptyList())
        if (stored.isNotBlank() && channels.isEmpty()) message = "无法读取本机订阅"
        if (channels.isNotEmpty()) channels = mergeCatalog(channels, emptyList())
        val saved = account.local("rss")
        if (saved.isNotBlank()) {
            runCatching { Json(saved) }
                .getOrNull()
                ?.let { data ->
                    channels
                        .filter { it.rss }
                        .forEach { channel ->
                            data.optJSONObject(channel.key)?.let { feeds[channel.key] = it }
                        }
                }
        }
        if (started && loaded) refresh(loadCatalog = true)
    }

    private suspend fun catalog() {
        val result =
            try {
                val response =
                    api.request(
                        "news-channels/default",
                        query =
                            mapOf(
                                "supportsPolymarket" to "true",
                                "supportsPreciousMetals" to "true",
                            ),
                    ) as JSONArray
                response.objects().map(::Channel).also { require(it.isNotEmpty()) }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                emptyList()
            }
        currentCoroutineContext().ensureActive()
        catalogFailed = result.isEmpty()
        if (catalogFailed && channels.isEmpty()) {
            channels = defaultChannels()
            return
        }
        if (!catalogFailed) {
            val from = if (account.local("channels").isEmpty()) emptyList() else channels
            persist(mergeCatalog(from, result))
        }
    }

    private fun persist(updated: List<Channel>) {
        channels = updated
        account.save("channels", encodeChannels(updated))
        if (enabled.none { it.id == selected }) enabled.firstOrNull()?.let { select(it.id) }
    }

    fun editChannels(updated: List<Channel>) {
        val previous = enabled.filter { it.rss }.map { it.feed }
        persist(updated)
        if (previous != enabled.filter { it.rss }.map { it.feed }) scope.launch { refreshRss() }
        account.queueSync { encodeChannels(channels) }
    }

    fun toggle(channel: Channel) =
        editChannels(channels.map { if (it.id == channel.id) it.toggle(!it.enabled) else it })

    suspend fun restoreCloud() {
        val previous = channels
        val (restored, version) = account.download()
        if (channels !== previous) throw HubError("本机订阅已更改，请重试")
        persist(mergeCatalog(restored, emptyList()))
        account.markSynced(version)
        refreshRss()
    }

    suspend fun saveRss(
        name: String,
        address: String,
        editing: Channel? = null,
        recommendation: Json? = null,
    ) {
        val url = address.trim().web() ?: throw HubError("请输入有效的 HTTP / HTTPS 订阅地址")
        if (name.isBlank()) throw HubError("请输入名称")
        fun duplicate() = channels.find { it.rss && it.feed.web() == url && it.id != editing?.id }
        duplicate()?.let {
            if (recommendation == null) throw HubError("已订阅此 RSS")
            if (!it.enabled) toggle(it)
            return
        }
        val owner = account.owner
        val body = Json().put("rssUrl", url).put("recommendationId", recommendation?.opt("id"))
        val resource = api.request("rss-resource", body) as Json
        if (owner != account.owner || editing != null && editing !in channels)
            throw CancellationException()
        if (duplicate() != null) throw HubError("已订阅此 RSS")
        val raw =
            editing?.raw?.copyJson()
                ?: Json()
                    .put("id", UUID.randomUUID().toString())
                    .put("isRss", true)
                    .put("enable", true)
        raw.put("title", name.trim())
            .put("tabTitle", name.trim())
            .put("rssUrl", url)
            .put("desc", resource.text("description"))
            .put("iconUrl", resource.text("iconUrl"))
        val channel = Channel(raw)
        editChannels(
            if (editing == null) listOf(channel) + channels
            else channels.map { if (it.id == editing.id) channel else it }
        )
    }

    private var refreshJob: Job? = null

    fun refresh(loadCatalog: Boolean = false) {
        if (refreshing && !loadCatalog) return
        refreshJob?.cancel()
        refreshJob =
            scope.launch {
                refreshing = true
                try {
                    if (loadCatalog || catalogFailed) catalog()
                    lastRefresh = System.currentTimeMillis()
                    coroutineScope {
                        launch { normalFeeds() }
                        launch { refreshRss() }
                        boardPaths.forEach { (code, path) ->
                            if (channels.any { it.code == code }) launch { board(code, path) }
                        }
                    }
                    val public = feeds.toMap().filterKeys { !it.startsWith("rss:") }
                    withContext(Dispatchers.IO) {
                        val file = cache.startWrite()
                        try {
                            file.write(Json(public).toString().toByteArray())
                            cache.finishWrite(file)
                        } catch (error: Exception) {
                            cache.failWrite(file)
                            throw error
                        }
                    }
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    message = "无法保存离线内容"
                } finally {
                    if (isActive) refreshing = false
                }
            }
    }

    private suspend fun normalFeeds() {
        val response =
            try {
                api.request("normal-news", query = mapOf("omitFailedChannels" to "true")) as Json
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                Json()
            }
        normalCodes.forEach { code -> applyRows(code, response.validItems(code)) }
    }

    private fun applyRows(key: String, rows: JSONArray?) {
        failures[key] = rows == null
        if (rows != null) feeds[key] = Json().put("items", rows)
    }

    private suspend fun board(code: String, path: String) {
        try {
            val result = api.request(path) as Json
            if (code == "github") {
                val periods = Json()
                for (period in listOf("daily", "weekly", "monthly")) {
                    val valid =
                        result.obj(period).rows("items").any {
                            it.title.isNotBlank() && it.url != null
                        }
                    failures["github:$period"] = !valid
                    periods.put(
                        period,
                        if (valid) result.obj(period) else feeds[code]?.optJSONObject(period),
                    )
                }
                require(periods.length() > 0)
                feeds[code] = periods
            } else {
                when (code) {
                    "applePodcasts" ->
                        result.put(
                            "items",
                            JSONArray(result.appleEpisodes().also { require(it.isNotEmpty()) }),
                        )
                    "artificialAnalysis" -> require(benchmark(result).isNotEmpty())
                    "codexRadar" -> require(radar(result).isNotEmpty())
                }
                feeds[code] = result
            }
            failures[code] = false
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            failures[code] = true
        }
    }

    suspend fun refreshRss() {
        val request = ++rssRequest
        val selected = enabled.filter { it.rss }
        val urls = selected.map { it.feed }.distinct()
        val response =
            try {
                if (urls.isEmpty()) JSONArray()
                else api.request("rss-news", Json().put("rssUrls", JSONArray(urls))) as JSONArray
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                JSONArray()
            }
        if (request != rssRequest) return
        val feedsByUrl =
            response
                .objects()
                .filterNot { it.optBoolean("error") }
                .associateBy { it.text("rssUrl") }
        selected.forEach { channel ->
            val feed = feedsByUrl[channel.feed]?.takeIf { it.validItems("items") != null }
            failures[channel.key] = feed == null
            if (feed != null) feeds[channel.key] = feed
        }
        val retained = channels.filter { it.rss }.map { it.key }.toSet()
        feeds.keys.filter { it.startsWith("rss:") && it !in retained }.forEach { feeds.remove(it) }
        account.save("rss", Json(feeds.toMap().filterKeys { it in retained }).toString())
    }

    // A tab, the overview and its editor can all be waiting for the same public quote.
    // Keep that request alive when one of the views leaves composition.
    fun loadMetals(period: String, force: Boolean = false) {
        if (!force && period in metals && failures["metals:$period"] != true) return
        val daily = period == "1D"
        val group = if (daily || period == "ALL") listOf(period) else ranges.subList(1, 4)
        if (fetchingMetals[period] == true) return
        scope.launch {
            group.forEach {
                fetchingMetals[it] = true
                failures.remove("metals:$it")
            }
            try {
                val suffix =
                    when (period) {
                        "1D" -> "/intraday"
                        "ALL" -> "/history"
                        else -> ""
                    }
                val data = api.request("news/precious-metals$suffix") as Json
                val snapshots =
                    withContext(Dispatchers.Default) { group.associateWith { Metals(data, it) } }
                metals.putAll(snapshots)
                group.forEach { failures["metals:$it"] = false }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                group.forEach { failures["metals:$it"] = true }
            } finally {
                group.forEach { fetchingMetals[it] = false }
            }
        }
    }

    fun loadOverview(settings: Overview, force: Boolean = false) {
        val section = "热点与市场"
        if (section in settings.hidden) return
        val codes = settings.sources(section, channels).filter(settings::includes).map { it.code }
        if ("preciousMetals" in codes) loadMetals("1D", force)
        if ("polymarket" !in codes || loadingOverviewEvents) return
        if (!force && overviewEvents != null && failures["overviewMarkets"] != true) return
        scope.launch {
            loadingOverviewEvents = true
            failures.remove("overviewMarkets")
            try {
                overviewEvents = api.events("all", null).marketEvents("all").take(3)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                failures["overviewMarkets"] = true
            } finally {
                loadingOverviewEvents = false
            }
        }
    }

    fun checkUpdate(silent: Boolean = false) {
        scope.launch {
            try {
                val version = (api.request("app/versions") as Json).obj("versions").obj("android")
                if (version.text("latestVersion").isEmpty()) throw HubError("暂无 Android 版本信息")
                update =
                    version.takeIf {
                        newerVersion(
                            it.text("latestVersion"),
                            it.optInt("latestVersionCode"),
                            BuildConfig.VERSION_NAME,
                            BuildConfig.VERSION_CODE,
                        )
                    }
                showUpdate = update != null
                if (!showUpdate && !silent) message = "已是最新版本"
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (!silent) message = error.hint
            }
        }
    }
}
