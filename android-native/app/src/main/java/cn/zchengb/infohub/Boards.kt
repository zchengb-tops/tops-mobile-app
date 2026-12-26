@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import kotlin.math.absoluteValue
import kotlinx.coroutines.*
import okhttp3.HttpUrl.Companion.toHttpUrl

@Composable
fun Heading(
    title: String,
    subtitle: String,
    url: String,
    logo: String? = null,
    updated: String = "",
) {
    val hub = LocalHub.current
    Row(
        Modifier.fillMaxWidth().clickable { hub.open(url) }.padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) {
            Label(title, 20, weight = FontWeight.Bold)
            Label(subtitle, 12, secondary)
        }
        if (updated.isNotBlank()) Label("$updated 更新", 11, secondary)
        if (logo != null) Asset(logo, Modifier.padding(start = 8.dp).size(31.dp))
    }
}

@Composable
fun Github(feed: Json, retry: () -> Unit) {
    val hub = LocalHub.current
    var index by rememberSaveable { mutableIntStateOf(0) }
    val key = listOf("daily", "weekly", "monthly")[index]
    val items = feed.obj(key).rows("items").filter { it.url != null && it.title.isNotEmpty() }
    Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).clickable { hub.open("https://github.com/trending") }) {
            Label("GitHub Trending", 19, weight = FontWeight.SemiBold)
            Label("发现近期热门的开源项目", 12, secondary, Modifier.padding(top = 5.dp))
        }
        Options(listOf("日榜", "周榜", "月榜"), index, Modifier.width(146.dp)) { index = it }
    }
    if (hub.failures["github:$key"] == true) {
        if (items.isEmpty()) Failed(retry) else if (hub.failures["github"] != true) Retry(retry)
    }
    items.forEachIndexed { i, row -> RepoRow(row, i, index) }
}

@Composable
fun RepoRow(row: Json, i: Int, period: Int = 0) {
    val hub = LocalHub.current
    val p = row.props
    Row(Modifier.fillMaxWidth().clickable { hub.open(row.url) }.padding(vertical = 14.dp)) {
        Rank(i)
        Column(Modifier.weight(1f), Arrangement.spacedBy(7.dp)) {
            Label(row.title, 15, weight = FontWeight.SemiBold)
            Label(p.text("description"), 13, secondary, lines = 2)
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (p.text("language").isNotEmpty())
                    Label(
                        p.text("language"),
                        11,
                        modifier =
                            Modifier.background(faint, CircleShape)
                                .padding(horizontal = 8.dp, vertical = 3.dp),
                    )
                Label("  ★ ${p.text("stars")}   ⑂ ${p.text("forks")}", 11, secondary)
            }
        }
        val growth = p.text("starsSince").substringBefore(" stars")
        if (growth.isNotBlank())
            Label(
                " ★ $growth ${listOf("今日新增","本周新增","本月新增")[period]}",
                10,
                secondary,
                Modifier.padding(top = 3.dp),
            )
    }
    HorizontalDivider(thickness = .5.dp)
}

@Composable
fun Arena(feed: Json) {
    val hub = LocalHub.current
    var tab by rememberSaveable { mutableIntStateOf(0) }
    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(
            "Agent Arena",
            Modifier.weight(1f).clickable {
                hub.open("https://arena.ai/blog/agent-arena-methodology/")
            },
            fontFamily = assetFont("MartinaPlantijn-Light"),
            fontSize = 24.sp,
        )
        Options(listOf("Models", "Labs"), tab, Modifier.width(148.dp)) { tab = it }
    }
    Label(
        "基于真实 Agent Mode 任务数据，模型通过随机分配参与评测。榜单综合任务成功、用户反馈、纠错能力与工具调用表现，衡量其在实际工作场景中的综合能力。",
        12,
        secondary,
        Modifier.padding(vertical = 6.dp),
    )
    val rows =
        feed.rows("items").filter { it.props.text("section") == if (tab == 0) "rank" else "lab" }
    if (rows.isEmpty()) EmptyFeed()
    rows.forEachIndexed { i, row -> ArenaRow(row, i) }
    TextButton({ hub.open("https://arena.ai/leaderboard/agent") }) { Text("View on arena.ai ↗") }
}

@Composable
fun Provider(label: String, size: Int = 22) {
    val value = label.lowercase().replace(" ", "")
    val vendor =
        mapOf(
                "claude" to "anthropic",
                "gpt" to "openai",
                "gemini" to "google",
                "kimi" to "moonshot",
                "glm" to "zai",
                "qwen" to "alibaba",
                "grok" to "xai",
                "deepseek" to "deepseek",
                "minimax" to "minimax",
                "mimo" to "xiaomi",
                "muse" to "meta",
                "z.ai" to "zai",
            )
            .entries
            .find { value.startsWith(it.key) }
            ?.value ?: value
    if (
        vendor in
            setOf(
                "openai",
                "anthropic",
                "google",
                "meta",
                "alibaba",
                "minimax",
                "moonshot",
                "xiaomi",
                "zai",
                "deepseek",
                "xai",
                "stepfun",
                "tencent",
                "thinky",
                "upstage",
            )
    ) {
        Asset(
            if (dark && vendor == "moonshot") "arena-moonshot-dark" else "arena-$vendor",
            Modifier.size(size.dp),
            if (dark && vendor in setOf("openai", "anthropic", "xai")) Color.White else null,
        )
    } else Box(Modifier.size(size.dp), Alignment.Center) { Label(label.take(1).uppercase(), 11) }
}

@Composable
fun ArenaRow(row: Json, i: Int) {
    val p = row.props
    val lab = p.text("section") == "lab"
    val vendor = if (lab) row.title else p.text("vendor")
    Row(
        Modifier.fillMaxWidth().padding(vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.width(28.dp)) {
            Rank(i)
            val delta = p.optInt("delta")
            Label(
                when {
                    delta > 0 -> "▲$delta"
                    delta < 0 -> "▼${delta.absoluteValue}"
                    else -> "–"
                },
                9,
                if (delta > 0) down else if (delta < 0) up else secondary,
            )
        }
        Provider(vendor)
        Column(Modifier.weight(1f).padding(horizontal = 8.dp)) {
            Label(row.title, 13, weight = FontWeight.SemiBold)
            Label(if (lab) p.text("bestModel") else vendor, 11, secondary)
        }
        val keys = listOf("score", "confirmedSuccess", "praiseComplaint", "steerability")
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            repeat(2) { line ->
                Row {
                    repeat(2) { cell ->
                        val k = line * 2 + cell
                        val number = p.number(keys[k])
                        Column(Modifier.width(59.dp)) {
                            Label(listOf("NET", "SUCCESS", "PRAISE", "STEER")[k], 8, secondary)
                            Label(
                                if (number == null) "—"
                                else
                                    (number * 100).f() +
                                        "%" +
                                        when {
                                            number > 0 -> " ▲"
                                            number < 0 -> " ▼"
                                            else -> ""
                                        },
                                10,
                                if (number == null || number == 0.0) secondary
                                else if (number > 0) down else up,
                                weight = FontWeight.SemiBold,
                            )
                        }
                    }
                }
            }
        }
    }
    HorizontalDivider(thickness = .5.dp)
}

const val radarUrl = "https://codex-reset-radar.pages.dev/#stationmaster-round"

data class RadarPoint(
    val effort: String,
    val iq: Double,
    val usd: Double?,
    val minutes: Double?,
    val estimated: Boolean,
)

fun radar(feed: Json): Map<String, List<RadarPoint>> =
    feed
        .rows("comprehensive_points")
        .mapNotNull {
            val name = it.text("model").lowercase()
            val effort = it.text("effort").lowercase()
            val iq = it.number("iq") ?: return@mapNotNull null
            if (name.isBlank() || effort.isBlank()) return@mapNotNull null
            name to
                RadarPoint(
                    effort,
                    iq,
                    it.number("average_price_usd")?.takeIf { n -> n >= 0 },
                    it.number("average_minutes")?.takeIf { n -> n >= 0 },
                    it.text("price_kind") == "estimated",
                )
        }
        .distinctBy { it.first to it.second.effort }
        .groupBy({ it.first }, { it.second })

@Composable
fun Radar(feed: Json, preview: Boolean = false) {
    val hub = LocalHub.current
    val models = remember(feed) { radar(feed) }
    val names = models.values.flatten().map { it.effort }.distinct()
    val order = listOf("off", "low", "medium", "high", "xhigh", "max", "ultra")
    val efforts = (order.filter { it in names } + names).distinct()
    if (preview) {
        models
            .mapValues { it.value.maxBy { point -> point.iq } }
            .entries
            .sortedByDescending { it.value.iq }
            .take(6)
            .forEach { (key, point) ->
                Row(
                    Modifier.fillMaxWidth()
                        .clickable { hub.open(radarUrl) }
                        .padding(vertical = 10.dp)
                ) {
                    Label(key, 14, modifier = Modifier.weight(1f))
                    Label(point.effort.uppercase() + "   ", 11, secondary)
                    Label(point.iq.f() + " IQ", 14, weight = FontWeight.SemiBold)
                }
            }
        return
    }
    Heading(
        "OpenAI Model Benchmark",
        "综合 IQ · 每题平均费用与耗时",
        radarUrl,
        updated = dateLabel(feed.text("source_updated_at")),
    )
    Row {
        efforts.forEach {
            Label(it.uppercase(), 10, secondary, Modifier.weight(1f), align = TextAlign.Center)
        }
    }
    models.entries.forEachIndexed { index, (name, points) ->
        val best = points.maxOf { it.iq }
        val tint = listOf(Color(0xff515dde), Color(0xff07865a), Color(0xffad6829))[index % 3]
        Label(
            name.replace('_', ' ').replaceFirst("gpt", "GPT"),
            15,
            modifier = Modifier.padding(vertical = 9.dp),
            weight = FontWeight.SemiBold,
        )
        Row(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
            efforts.forEach { effort ->
                val value = points.find { it.effort == effort }
                val selected = value != null && value.iq == best && points.any { it.iq < best }
                Column(
                    Modifier.weight(1f)
                        .background(
                            if (selected) tint.copy(.12f) else Color.Transparent,
                            RoundedCornerShape(6.dp),
                        )
                        .padding(vertical = 7.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Label(
                        value?.iq?.let { if (it % 1 == 0.0) it.f(0) else it.f() } ?: "—",
                        15,
                        if (selected && !dark) tint else ink,
                        weight = FontWeight.SemiBold,
                        lines = 1,
                    )
                    val price =
                        value?.usd?.let { if (it > 0 && it < .01) "<$0.01" else "$" + it.f(2) }
                            ?: "—"
                    Label(
                        (if (value?.estimated == true) "≈" else "") + price,
                        10,
                        secondary,
                        lines = 1,
                    )
                    Label(value?.minutes?.let { it.f() + " min" } ?: "—", 10, secondary, lines = 1)
                }
            }
        }
        HorizontalDivider()
    }
}

val metrics = listOf("intelligence", "speed", "cost")

data class Reading(val value: Double, val rank: Int, val fraction: Float)

class Model(val name: String) {
    var url: String? = null
    val readings = mutableMapOf<String, Reading>()

    fun format(key: String): String {
        val value = readings[key]?.value ?: return "—"
        return when (key) {
            "speed" -> value.f(0)
            "cost" -> "$" + value.f(3)
            else -> value.f()
        }
    }
}

fun benchmark(feed: Json): List<Model> {
    val models = linkedMapOf<String, Model>()
    metrics.forEach { metric ->
        val chart = feed.rows("charts").firstOrNull { it.text("key") == metric } ?: return@forEach
        val points =
            chart
                .rows("points")
                .filter { it.text("label").isNotBlank() && (it.number("value") ?: -1.0) >= 0 }
                .distinctBy { it.text("label") }
                .sortedBy { it.getDouble("value") * (if (metric == "cost") 1 else -1) }
        val maximum = points.maxOfOrNull { it.getDouble("value") }?.takeIf { it > 0 } ?: 1.0
        var rank = 0
        points.forEachIndexed { i, point ->
            val value = point.getDouble("value")
            if (i == 0 || value != points[i - 1].getDouble("value")) rank = i + 1
            val name = point.text("label")
            val model = models.getOrPut(name) { Model(name) }
            val link = point.text("details_url", "detailsUrl")
            if (model.url == null && link.isNotBlank())
                model.url =
                    "https://artificialanalysis.ai/".toHttpUrl().resolve(link)?.toString()?.web()
            model.readings[metric] = Reading(value, rank, (value / maximum).toFloat())
        }
    }
    return models.values.toList()
}
