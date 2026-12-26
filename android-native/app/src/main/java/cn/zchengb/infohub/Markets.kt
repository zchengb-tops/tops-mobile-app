package cn.zchengb.infohub

import androidx.compose.runtime.*
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneOffset
import kotlinx.coroutines.CancellationException

val categories =
    listOf(
            "all",
            "politics",
            "sports",
            "crypto",
            "compute",
            "esports",
            "iran",
            "finance",
            "geopolitics",
            "tech",
            "ai",
            "elections",
            "pop-culture",
            "economy",
            "weather",
            "science",
            "business",
            "world",
            "other",
        )
        .zip("全部 政治 体育 加密货币 算力 电竞 伊朗 金融 地缘政治 科技 人工智能 选举 流行文化 经济 天气 科学 商业 国际 其他".split(" "))
        .toMap()
val validCursor = Regex("[a-zA-Z0-9_-]{1,2048}={0,2}")
const val polyHome = "https://zchengb.top/polymarket/"
private val imagePattern =
    Regex(
        """([a-z0-9_+-]([a-z0-9_.+-]|%20)*/){0,6}[a-z0-9_+-]([a-z0-9_.+-]|%20)*\.(jpe?g|png|webp|gif|avif)""",
        RegexOption.IGNORE_CASE,
    )
val Json.polyIcon
    get() =
        text("iconUrl").takeIf {
            it.startsWith(polyHome + "media/") &&
                imagePattern.matches(it.removePrefix(polyHome + "media/"))
        }
val Json.outcomes
    get() =
        rows("outcomes").filter {
            val value = it.opt("probability")
            it.text("label").isNotBlank() && value is Number && value.toDouble() in 0.0..1.0
        }

fun Json.marketEvents(category: String): List<Json> {
    val all = getJSONArray("events")
    val rows =
        all.objects().filter {
            it.title.isNotBlank() &&
                it.text("slug").matches(Regex("[a-z0-9][a-z0-9-]{0,254}")) &&
                it.outcomes.isNotEmpty()
        }
    require(rows.isNotEmpty() || all.length() == 0)
    return rows
        .filter { event ->
            val tags = event.strings("categories").filter { it in categories && it != "all" }
            category == "all" || category in tags.ifEmpty { listOf("other") }
        }
        .distinctBy { it.text("slug") }
}

class Predictions(private val api: Api, initial: String) {
    var category by mutableStateOf(initial.takeIf { it in categories } ?: "all")
        private set

    enum class Page {
        FIRST,
        MORE,
    }

    // A successful empty page must not start a fresh request on every visit.
    var events by mutableStateOf<List<Json>?>(null)
        private set

    var loading by mutableStateOf<Page?>(null)
        private set

    var failed by mutableStateOf<Page?>(null)
        private set

    var time by mutableStateOf("")
        private set

    var cursor by mutableStateOf<String?>(null)
        private set

    var emptyPages by mutableIntStateOf(0)
        private set

    private val seen = mutableSetOf<String>()
    private var generation = 0

    fun select(value: String) {
        if (value == category) return
        generation++
        category = value
        events = null
        cursor = null
        emptyPages = 0
        time = ""
        failed = null
        loading = null
    }

    suspend fun fetch(target: Page = Page.FIRST) {
        val more = target == Page.MORE
        if (loading == Page.FIRST || more && (loading != null || cursor == null)) return
        val next = if (more) cursor else null
        val request = ++generation
        loading = target
        failed = null
        try {
            val response = api.events(category, next)
            if (request != generation) return
            val page = response.marketEvents(category)
            val after = response.text("nextCursor").ifEmpty { null }
            require(
                response.isNull("nextCursor") ||
                    response.opt("nextCursor") is String &&
                        after != null &&
                        validCursor.matches(after)
            )
            if (more) require(after == null || after != next && after !in seen)
            if (!more) {
                seen.clear()
                emptyPages = 0
                time = dateLabel(response.text("fetchedAt"))
            } else if (next != null) seen.add(next)
            val previous = if (more) events.orEmpty() else emptyList()
            val combined = (previous + page).distinctBy { it.text("slug") }
            emptyPages = if (combined.size == previous.size) emptyPages + 1 else 0
            events = combined
            cursor = after
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            if (request == generation) failed = target
        } finally {
            if (request == generation) loading = null
        }
    }
}

val ranges = listOf("1D", "1M", "6M", "1Y", "ALL")

data class Quote(val stamp: String, val time: Long, val price: Double)

data class Line(
    val gold: Boolean,
    val quotes: List<Quote>,
    val source: String?,
    val fetchedAt: String,
) {
    val prices = quotes.associateBy { it.time }
    val stats =
        quotes
            .map { it.price }
            .let { listOf(it.maxOrNull(), it.minOrNull(), it.average().takeIf(Double::isFinite)) }

    fun change(price: Double) = (price / quotes.first().price - 1) * 100

    fun price(number: Double?) =
        number?.let { String.format(java.util.Locale.US, if (gold) "%,.2f" else "%,.3f", it) }
            ?: "—"
}

data class Exchange(val domestic: Boolean, val lines: List<Line>) {
    val name
        get() = if (domestic) "国内" else "国际"

    val currency
        get() = if (domestic) "¥" else "$"

    val unit
        get() = if (domestic) "克" else "盎司"

    val latest = lines.mapNotNull { it.quotes.lastOrNull() }.maxByOrNull { it.time }

    fun ratio(time: Long?): Double? {
        val gold = lines[0].prices[time]?.price ?: return null
        val silver = lines[1].prices[time]?.price ?: return null
        return (gold / silver).takeIf(Double::isFinite)
    }
}

class Metals(data: Json, val period: String) {
    val today = data.text("date")
    val intraday = period == "1D"

    private fun series(raw: Json, gold: Boolean, symbol: String): Line {
        val prices = raw.obj("prices")
        val values =
            prices
                .keys()
                .asSequence()
                .mapNotNull { stamp ->
                    val price = (prices.opt(stamp) as? Number)?.toDouble() ?: return@mapNotNull null
                    if (
                        !price.isFinite() ||
                            price <= 0 ||
                            stamp.length != (if (intraday) 16 else 10)
                    )
                        return@mapNotNull null
                    if (intraday && (stamp.take(10) > today || raw.text("symbol") != symbol))
                        return@mapNotNull null
                    val time =
                        runCatching {
                                if (intraday)
                                    LocalDateTime.parse(stamp).toEpochSecond(ZoneOffset.UTC)
                                else LocalDate.parse(stamp).toEpochDay() * 86400
                            }
                            .getOrNull() ?: return@mapNotNull null
                    Quote(stamp, time, price)
                }
                .sortedBy { it.time }
                .toList()
        val valid =
            values.size >= (if (intraday) 1 else 2) &&
                values.sumOf { it.price }.isFinite() &&
                (values.maxOf { it.price } / values.minOf { it.price } * 10000).isFinite()
        val link =
            raw.text("sourceUrl").web()?.takeIf {
                it.startsWith("https://finance.sina.com.cn/") ||
                    it.startsWith("https://www.sge.com.cn/")
            }
        return Line(gold, if (valid) values else emptyList(), link, raw.text("fetchedAt"))
    }

    val markets: List<Exchange>
    val timeline: List<Quote>
    val time: String
    val previous: Boolean

    init {
        require(period in ranges)
        if (intraday)
            require(
                data.text("timeZone") == "Asia/Shanghai" &&
                    LocalDate.parse(today).toString() == today
            )
        val source = if (intraday) data.getJSONObject("series") else data
        markets =
            listOf(false, true).map { domestic ->
                val suffix = if (domestic) "CnyGram" else "UsdOz"
                val lines =
                    listOf(
                        series(source.obj("gold$suffix"), true, if (domestic) "Au(T+D)" else "XAU"),
                        series(
                            source.obj("silver$suffix"),
                            false,
                            if (domestic) "Ag(T+D)" else "XAG",
                        ),
                    )
                val last = lines.mapNotNull { it.quotes.lastOrNull() }.maxByOrNull { it.time }
                val days = mapOf("1M" to 30, "6M" to 180, "1Y" to 365)[period]
                Exchange(
                    domestic,
                    lines.map { line ->
                        line.copy(
                            quotes =
                                line.quotes.filter {
                                    when {
                                        last == null -> false
                                        intraday -> it.stamp.take(10) == last.stamp.take(10)
                                        days == null -> true
                                        else -> it.time >= last.time - (days - 1) * 86400L
                                    }
                                }
                        )
                    },
                )
            }
        val lines = markets.flatMap { it.lines }
        timeline = lines.flatMap { it.quotes }.distinctBy { it.time }.sortedBy { it.time }
        require(timeline.isNotEmpty())
        time =
            lines
                .filter { it.quotes.isNotEmpty() }
                .mapNotNull { timestamp(it.fetchedAt) }
                .maxOrNull()
                ?.let { dateLabel(it.toString()) }
                .orEmpty()
        previous = intraday && markets.none { it.latest?.stamp?.take(10) == today }
    }

    // Separate intraday sessions can fall on different Beijing dates.
    fun axis(market: Exchange) =
        if (!intraday) timeline
        else market.lines.flatMap { it.quotes }.distinctBy { it.time }.sortedBy { it.time }

    fun x(time: Long, ticks: List<Quote> = timeline): Float {
        val length = ticks.last().time - ticks.first().time
        return if (length == 0L) .5f else .01f + .98f * (time - ticks.first().time) / length
    }
}
