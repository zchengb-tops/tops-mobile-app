package cn.zchengb.infohub

import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONArray
import org.json.JSONObject

typealias Json = JSONObject

fun Json.text(vararg keys: String): String =
    keys
        .firstNotNullOfOrNull { key ->
            opt(key)
                ?.takeIf { it is String || it is Number }
                ?.toString()
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
        }
        .orEmpty()

fun Json.number(key: String) = text(key).toDoubleOrNull()?.takeIf { it.isFinite() }

fun Json.obj(key: String) = optJSONObject(key) ?: Json()

fun JSONArray.objects() = (0 until length()).mapNotNull { optJSONObject(it) }

fun Json.rows(key: String) = optJSONArray(key)?.objects().orEmpty()

fun Json.strings(key: String) =
    optJSONArray(key)
        ?.let { array -> (0 until array.length()).mapNotNull { array.opt(it) as? String } }
        .orEmpty()

fun String.web(): String? {
    if (
        any { it.isISOControl() || it == '\\' } ||
            !startsWith("https://", true) && !startsWith("http://", true)
    )
        return null
    val url = toHttpUrlOrNull() ?: return null
    return url.takeIf { it.username.isEmpty() && it.password.isEmpty() }?.toString()
}

// WebView rejects plaintext links, including HTTP steps in a provider redirect chain.
fun String.readerUrl(): String? = web()?.replaceFirst(Regex("^http://"), "https://")

fun Json.copyJson() = Json(toString())

fun Json.validItems(key: String): JSONArray? {
    val rows = optJSONArray(key) ?: return null
    return rows.takeIf {
        (0 until rows.length()).all { (rows.optJSONObject(it)?.length() ?: 0) > 0 }
    }
}

val sections =
    linkedMapOf(
        "热点与市场" to listOf("sina", "zhihu", "stock", "preciousMetals", "polymarket"),
        "阅读与见闻" to listOf("sspai", "36kr", "nnGroup", "history"),
        "开源与技术" to listOf("github", "tiobe", "arena", "codexRadar", "artificialAnalysis"),
        "影音生活" to listOf("xiaoyuzhou", "applePodcasts", "bilibili", "doubanMovie"),
        "我的订阅" to emptyList(),
    )
val builtinNames =
    linkedMapOf(
        "featured" to "总览",
        "sina" to "微博",
        "zhihu" to "知乎",
        "sspai" to "少数派",
        "arena" to "Arena",
        "xiaoyuzhou" to "小宇宙 FM",
        "stock" to "实时沪深",
        "36kr" to "36 氪",
        "doubanMovie" to "豆瓣",
        "bilibili" to "哔哩哔哩",
        "nnGroup" to "NN/g",
        "tiobe" to "TIOBE",
        "history" to "历史薄",
        "github" to "GitHub",
        "artificialAnalysis" to "AI Analysis",
        "applePodcasts" to "Apple Podcasts",
        "codexRadar" to "Codex Radar",
        "polymarket" to "Polymarket",
        "preciousMetals" to "金银市场",
    )
private val detailLabels =
    sections.values
        .flatten()
        .zip(
            listOf(
                "热搜",
                "热榜",
                "行情",
                "金银报价",
                "热门预测",
                "近期文章",
                "热门文章",
                "设计阅读",
                "历史事件",
                "日榜推荐",
                "语言排行",
                "模型排行",
                "综合 IQ",
                "智能指数",
                "播客榜单",
                "播客榜单",
                "每周必看",
                "电影口碑榜",
            )
        )
        .toMap()
val boardPaths =
    mapOf(
        "artificialAnalysis" to "news/artificial-analysis",
        "applePodcasts" to "news/apple-podcasts",
        "codexRadar" to "news/codex-radar",
        "github" to "news/github",
    )
val normalCodes =
    builtinNames.keys - boardPaths.keys - setOf("featured", "polymarket", "preciousMetals")

class Channel(source: Json) {
    val raw =
        source.copyJson().apply {
            if (!optBoolean("isRss") && text("channelCode", "id") == "preciousMetals") {
                val channelTitle = builtinNames.getValue("preciousMetals")
                put("title", channelTitle)
                put("tabTitle", channelTitle)
                if (!isNull("name")) put("name", channelTitle)
            } else if (isNull("title")) put("title", text("name", "tabTitle"))
            if (isNull("desc")) put("desc", opt("description"))
            if (isNull("enable")) put("enable", optBoolean("isDefaultSubscribed"))
        }
    val rss = raw.optBoolean("isRss")
    val feed = raw.text("rssUrl", "rssLink")
    val code = if (rss) "rss" else raw.text("channelCode", "id")
    val id = if (rss) raw.text("id").ifEmpty { feed } else code
    val title = raw.text("tabTitle", "title", "name").ifEmpty { builtinNames[code].orEmpty() }
    val name = raw.text("title", "name").ifEmpty { title }
    val detail =
        raw.text("desc", "description").ifBlank {
            when (code) {
                "featured" -> "汇集热点、阅读、开源与影音，快速发现值得关注的资讯"
                "github" -> "GitHub Trending · 日榜、周榜、月榜"
                "artificialAnalysis" -> "Artificial Analysis · 模型智能、速度与任务成本对比"
                else -> ""
            }
        }
    val enabled = raw.optBoolean("enable", raw.optBoolean("isDefaultSubscribed"))
    val supported = if (rss) feed.web() != null else code in builtinNames
    val key = if (rss) "rss:$feed" else code
    val detailId = "$id:${detailLabels[code] ?: "最新文章"}"

    fun toggle(on: Boolean) = Channel(raw.copyJson().put("enable", on))
}

fun defaultChannels() =
    builtinNames.map { (code, title) ->
        Channel(
            Json()
                .put("channelCode", code)
                .put("id", code)
                .put("title", title)
                .put("tabTitle", title)
                .put("enable", true)
        )
    }

fun encodeChannels(channels: List<Channel>) = JSONArray(channels.map { it.raw }).toString()

fun decodeChannels(content: String): List<Channel> {
    val array = JSONArray(content)
    val parsed = array.objects().map(::Channel)
    require(
        parsed.size == array.length() &&
            parsed.all { it.id.isNotEmpty() && it.title.isNotEmpty() && (!it.rss || it.supported) }
    )
    require(parsed.distinctBy { it.id }.size == parsed.size)
    return parsed
}

fun mergeCatalog(stored: List<Channel>, remote: List<Channel>): List<Channel> {
    val extra = setOf("applePodcasts", "codexRadar", "polymarket", "preciousMetals")
    val incoming =
        remote.filter {
            it.supported &&
                !it.rss &&
                (it.raw.optBoolean("isAppEnabled") ||
                    it.code == "artificialAnalysis" ||
                    it.code in extra && it.raw.optBoolean("isExtensionEnabled"))
        }
    val merged = (stored + incoming).distinctBy { it.id }.toMutableList()
    defaultChannels()
        .filter { it.code in setOf("featured", "github", "artificialAnalysis") }
        .forEach { channel ->
            if (merged.none { it.id == channel.id })
                merged.add(if (channel.code == "featured") 0 else merged.size, channel)
        }
    return merged
}

data class Overview(
    val showSectionTitles: Boolean = false,
    val order: List<String> = sections.keys.toList(),
    val hidden: Set<String> = emptySet(),
    val hiddenChannels: Set<String> = emptySet(),
    val hiddenDetails: Set<String> = emptySet(),
) {
    fun sources(name: String, catalog: List<Channel>): List<Channel> =
        if (name == "我的订阅") catalog.filter { it.rss && it.enabled && it.supported }
        else sections[name].orEmpty().mapNotNull { code -> catalog.find { it.code == code } }

    fun includes(channel: Channel) =
        channel.id !in hiddenChannels && channel.detailId !in hiddenDetails

    fun toggle(channel: Channel) =
        copy(
            hiddenChannels =
                if (includes(channel)) hiddenChannels + channel.id else hiddenChannels - channel.id,
            hiddenDetails = hiddenDetails - channel.detailId,
        )

    fun json(): Json =
        Json()
            .put("showSectionTitles", showSectionTitles)
            .put("order", JSONArray(order))
            .put("hidden", JSONArray(hidden))
            .put("hiddenChannels", JSONArray(hiddenChannels))
            .put("hiddenDetails", JSONArray(hiddenDetails))

    companion object {
        fun parse(payload: Json): Overview {
            val legacy =
                mapOf(
                    "此刻热议" to listOf("sina", "zhihu"),
                    "市场动态" to sections.getValue("热点与市场").drop(2),
                    "值得一读" to listOf("sspai", "36kr", "nnGroup"),
                    "回望今天" to listOf("history"),
                    "更多资讯" to emptyList(),
                    "发现开源" to listOf("github"),
                    "技术榜单" to sections.getValue("开源与技术").drop(1),
                    "听听看看" to sections.getValue("影音生活"),
                )
            for (key in listOf("order", "hidden", "hiddenChannels", "hiddenDetails")) {
                require(payload.getJSONArray(key).length() == payload.strings(key).size)
            }
            require(payload.opt("showSectionTitles") is Boolean)
            val order =
                payload.strings("order").mapNotNull { name ->
                    if (name in sections) name
                    else sections.entries.find { legacy[name]?.firstOrNull() in it.value }?.key
                }
            val hidden = payload.strings("hidden")
            return Overview(
                payload.getBoolean("showSectionTitles"),
                (order + sections.keys).distinct(),
                hidden.intersect(sections.keys),
                (payload.strings("hiddenChannels") + hidden.flatMap { legacy[it].orEmpty() })
                    .toSet(),
                payload.strings("hiddenDetails").toSet(),
            )
        }
    }
}

val Json.title
    get() = text("title", "name")
val Json.url
    get() = text("originLink", "url", "link").web()
val Json.props
    get() = obj("properties")
val Json.published
    get() = text("publishDate", "pubDate").ifEmpty { props.text("publishDate", "publishTime") }

fun List<Json>.sameDay(zone: ZoneId = ZoneId.systemDefault()): Boolean {
    val day =
        firstOrNull()?.let { timestamp(it.published)?.atZone(zone)?.toLocalDate() } ?: return false
    return all { timestamp(it.published)?.atZone(zone)?.toLocalDate() == day }
}

val Json.art
    get() =
        text("hdCoverUrl", "coverUrl", "banner", "coverImage", "artworkUrl")
            .ifEmpty { props.text("cover", "firstFrame", "banner", "logoUrl") }
            .replaceFirst(Regex("^http://"), "https://")
            .web()

fun Json.thumbnail(feed: String) =
    text("thumbnail")
        .takeIf { it.isNotEmpty() }
        ?.let { feed.toHttpUrlOrNull()?.resolve(it)?.toString()?.web() }

fun Json.audio() =
    text("mediaUrl")
        .web()
        ?.toHttpUrlOrNull()
        ?.takeIf {
            it.isHttps &&
                it.port == 443 &&
                it.host.matches(Regex(""".+\.[a-z][a-z0-9-]*""")) &&
                it.host.substringAfterLast('.') !in
                    setOf("local", "internal", "localhost", "test", "invalid", "example", "onion")
        }
        ?.toString()

fun Json.appleEpisodes() =
    rows("episodes")
        .filter { row ->
            val link = row.url?.toHttpUrlOrNull()
            val rank = row.number("rank") ?: 0.0
            row.text("id").matches(Regex("[0-9]+")) &&
                row.title.isNotBlank() &&
                row.text("showTitle").isNotBlank() &&
                rank >= 1 &&
                rank % 1 == 0.0 &&
                link?.isHttps == true &&
                link.host == "podcasts.apple.com" &&
                link.port == 443 &&
                link.queryParameter("i") == row.text("id")
        }
        .distinctBy { it.text("id") }
        .map { row ->
            row.copyJson()
                .put("author", row.text("showTitle"))
                .put("duration", row.opt("durationSeconds"))
                .put(
                    "artworkUrl",
                    row.art?.takeIf {
                        it.toHttpUrlOrNull()?.host?.endsWith(".mzstatic.com") == true
                    },
                )
        }

fun newerVersion(version: String, build: Int, current: String, currentBuild: Int): Boolean {
    if (!version.matches(Regex("""[0-9]+(\.[0-9]+)*"""))) return false
    val remote = version.split('.').map { it.toIntOrNull() ?: return false }
    val local = current.split('.').map { it.toInt() }
    repeat(maxOf(remote.size, local.size)) { i ->
        val a = remote.getOrElse(i) { 0 }
        val b = local.getOrElse(i) { 0 }
        if (a != b) return a > b
    }
    return build > currentBuild
}

val beijing: ZoneId = ZoneId.of("Asia/Shanghai")

fun timestamp(text: String): Instant? {
    text.toLongOrNull()?.let {
        return Instant.ofEpochMilli(if (it in 1..9999999999) it * 1000 else it)
    }
    val iso = text.trim().replace(' ', 'T').replace('/', '-')
    return runCatching { Instant.parse(iso) }.getOrNull()
        ?: runCatching { OffsetDateTime.parse(iso).toInstant() }.getOrNull()
        ?: runCatching { LocalDateTime.parse(iso).atZone(beijing).toInstant() }.getOrNull()
        ?: runCatching { LocalDate.parse(iso).atStartOfDay(beijing).toInstant() }.getOrNull()
        ?: runCatching {
                ZonedDateTime.parse(text, DateTimeFormatter.RFC_1123_DATE_TIME).toInstant()
            }
            .getOrNull()
}

fun dateLabel(text: String, format: String = "MM/dd HH:mm", zone: ZoneId = ZoneId.systemDefault()) =
    timestamp(text)
        ?.atZone(zone)
        ?.format(DateTimeFormatter.ofPattern(format, Locale.CHINA))
        .orEmpty()

fun Double.f(decimals: Int = 1) = String.format(Locale.US, "%.${decimals}f", this)

fun compact(value: String) =
    value.toDoubleOrNull()?.let {
        when {
            it >= 100000000 -> (it / 100000000).f() + "亿"
            it >= 10000 -> (it / 10000).f() + "万"
            else -> value
        }
    } ?: value

val Json.summary
    get() =
        text("brief", "desc", "description", "summary", "content").ifEmpty {
            props.text("summary", "excerpt", "recommendReason")
        }
