@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import kotlin.math.*
import kotlinx.coroutines.*

private val blue = Color(0xff2659d6)
private val gold = Color(0xffbc7700)
private val silver = Color(0xff3979b9)

private fun volume(row: Json): String {
    val n =
        (row.opt("volume24hUsd") as? Number)?.toDouble()?.takeIf { it.isFinite() && it >= 0 }
            ?: return ""
    return "$" +
        when {
            n >= 1e9 -> (n / 1e9).f(2) + "B"
            n >= 1e6 -> (n / 1e6).f(2) + "M"
            n >= 1000 -> (n / 1000).f(2) + "K"
            else -> n.f(2)
        }
}

@Composable
private fun MarketTitle(title: String, desc: String, time: String, metals: Boolean = false) {
    val hub = LocalHub.current
    Column(
        Modifier.fillMaxWidth().padding(vertical = 10.dp).clickable(enabled = !metals) {
            hub.open(polyHome)
        },
        Arrangement.spacedBy(6.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(3.dp, 18.dp).background(if (metals) gold else blue, CircleShape))
            Label(
                title,
                20,
                modifier = Modifier.padding(start = 8.dp).weight(1f),
                weight = FontWeight.SemiBold,
            )
            if (metals && time.isNotEmpty()) Label("$time 更新", 11, secondary)
        }
        Row(Modifier.padding(start = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            Label(desc, 12, secondary, Modifier.weight(1f))
            if (metals) {
                Box(Modifier.size(13.dp, 3.dp).background(gold, CircleShape))
                Label(" 黄金   ", 12)
                Box(Modifier.size(13.dp, 3.dp).background(silver, CircleShape))
                Label(" 白银", 12)
            }
        }
    }
}

@Composable
fun PredictionHeader(poly: Predictions, select: (String) -> Unit) {
    Box(contentAlignment = Alignment.CenterEnd) {
        MarketTitle("Prediction Markets", "查看热门事件的隐含概率与 24 小时成交量", poly.time)
        Asset("channel-polymarket", Modifier.size(40.dp).alpha(.06f))
        if (poly.time.isNotEmpty()) Label("${poly.time} 更新", 11, secondary)
    }
    FlowRow(
        Modifier.fillMaxWidth().padding(vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        categories.forEach { (key, title) ->
            val current = poly.category == key
            val fill by animateColorAsState(if (current) blue else faint, label = "Category")
            Label(
                title,
                12,
                if (current) Color.White else ink,
                Modifier.clip(CircleShape)
                    .background(fill)
                    .clickable { select(key) }
                    .padding(horizontal = 12.dp, vertical = 7.dp),
                FontWeight.Medium,
            )
        }
    }
}

fun LazyListScope.predictionRows(poly: Predictions, scope: CoroutineScope, active: Boolean) {
    val events = poly.events.orEmpty()
    items(events, key = { it.text("slug") }) { EventRow(it) }
    item {
        val cursor = poly.cursor
        val retryMore = poly.failed == Predictions.Page.MORE || poly.emptyPages >= 3
        // Showing the spinner must not remove the effect that owns the request.
        val autoLoad =
            active &&
                cursor != null &&
                !retryMore &&
                poly.failed == null &&
                poly.loading != Predictions.Page.FIRST
        LaunchedEffect(poly.category, cursor, autoLoad) {
            if (autoLoad) poly.fetch(Predictions.Page.MORE)
        }
        when {
            poly.loading == Predictions.Page.MORE -> Busy(56.dp)
            cursor == null && events.isEmpty() -> EmptyFeed()
            cursor != null &&
                retryMore &&
                poly.failed != Predictions.Page.FIRST &&
                poly.loading == null ->
                TextButton({ scope.launch { poly.fetch(Predictions.Page.MORE) } }) { Text("重新加载") }
        }
    }
}

private val Json.outcomeName
    get() =
        when (val key = text("label")) {
            "Yes" -> "是"
            "No" -> "否"
            else -> key
        }

private fun probabilityLabel(value: Double) = (value * 100).f(2).trimEnd('0').trimEnd('.') + "%"

@Composable
fun MarketSummary(hub: Hub, code: String, retry: () -> Unit) {
    val metals = code == "preciousMetals"
    val failed = hub.failures[if (metals) "metals:1D" else "overviewMarkets"] == true
    val quotes = hub.metals["1D"]
    val events = hub.overviewEvents
    when {
        metals && quotes != null -> {
            if (failed) Retry(retry)
            quotes.markets.forEach { market ->
                Row(Modifier.fillMaxWidth().padding(vertical = 7.dp), Arrangement.spacedBy(16.dp)) {
                    market.lines.forEach { line -> MetalQuote(market, line, Modifier.weight(1f)) }
                }
            }
        }
        !metals && events != null -> {
            if (failed) Retry(retry)
            if (events.isEmpty())
                Label("暂无开放的预测事件", 13, secondary, Modifier.padding(vertical = 10.dp))
            else events.forEach { EventSummary(it) }
        }
        failed -> TextButton(onClick = retry) { Label("加载失败，点击重试", 13, orange) }
        else -> Busy(64.dp)
    }
}

@Composable
private fun MetalQuote(market: Exchange, line: Line, modifier: Modifier) {
    val hub = LocalHub.current
    val quote = line.quotes.lastOrNull()
    if (quote == null) {
        Spacer(modifier)
        return
    }
    Column(
        modifier.clickable(enabled = line.source != null) { hub.open(line.source) },
        Arrangement.spacedBy(4.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Box(Modifier.size(7.dp).background(if (line.gold) gold else silver, CircleShape))
            Label(market.name + if (line.gold) "黄金" else "白银", 13, weight = FontWeight.Medium)
            Label("/ " + market.unit, 11, secondary)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Label(
                market.currency + line.price(quote.price),
                17,
                modifier = Modifier.alignByBaseline(),
                weight = FontWeight.SemiBold,
            )
            Change(line.change(quote.price), Modifier.alignByBaseline())
        }
        Label(quote.stamp.replace("T", " ") + if (market.domestic) " 延时" else "", 11, secondary)
    }
}

@Composable
private fun EventSummary(event: Json) {
    val hub = LocalHub.current
    val leader = event.outcomes.maxByOrNull { it.getDouble("probability") } ?: return
    val amount = volume(event)
    Row(
        Modifier.fillMaxWidth()
            .clickable { hub.open(polyHome + "event/" + event.text("slug")) }
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        event.polyIcon?.let { Artwork(it, Modifier.size(30.dp), 7) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Label(event.title, 15, weight = FontWeight.Medium, lines = 2)
            Label(leader.outcomeName, 12, secondary, lines = 1)
        }
        Column(
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Label(
                probabilityLabel(leader.getDouble("probability")),
                16,
                blue,
                weight = FontWeight.SemiBold,
            )
            if (amount.isNotEmpty()) Label("24h $amount", 11, secondary)
        }
    }
}

@Composable
private fun EventRow(event: Json) {
    val hub = LocalHub.current
    val outcomes = event.outcomes
    val leader = outcomes.maxByOrNull { it.getDouble("probability") }
    Column(
        Modifier.fillMaxWidth()
            .clickable { hub.open(polyHome + "event/" + event.text("slug")) }
            .padding(vertical = 12.dp),
        Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            event.polyIcon?.let { Artwork(it, Modifier.size(32.dp), 8) }
            Label(
                event.title,
                15,
                modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
                weight = FontWeight.SemiBold,
                lines = 2,
            )
            Label(volume(event), 12, secondary)
        }
        outcomes.forEach { outcome ->
            val pct = outcome.getDouble("probability")
            val top = outcome == leader
            Row(verticalAlignment = Alignment.CenterVertically) {
                outcome.polyIcon?.let { Artwork(it, Modifier.padding(end = 6.dp).size(18.dp), 9) }
                Label(
                    outcome.outcomeName,
                    13,
                    if (top) ink else secondary,
                    Modifier.weight(1f),
                    lines = 1,
                )
                Label(volume(outcome), 11, secondary, Modifier.padding(end = 8.dp))
                Box(Modifier.width(68.dp).height(4.dp).background(faint, CircleShape)) {
                    Box(
                        Modifier.fillMaxHeight()
                            .fillMaxWidth(pct.toFloat())
                            .background(blue.copy(if (top) 1f else .4f), CircleShape)
                    )
                }
                Label(
                    probabilityLabel(pct),
                    13,
                    if (top) blue else secondary,
                    Modifier.width(62.dp),
                    FontWeight.Medium,
                    align = TextAlign.End,
                )
            }
        }
    }
    HorizontalDivider(thickness = .5.dp)
}

@Composable
fun MetalsHeader(period: String, snapshot: Metals?, select: (String) -> Unit) {
    val description =
        when {
            snapshot?.previous == true -> "今日暂无报价，显示最近行情 · 北京时间"
            period == "1D" -> "分时走势 · 北京时间"
            else -> "观察国际金价与国内金价走势"
        }
    MarketTitle(
        builtinNames.getValue("preciousMetals"),
        description,
        snapshot?.time.orEmpty(),
        true,
    )
    Options(ranges, ranges.indexOf(period), Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
        select(ranges[it])
    }
}

@Composable
fun MetalsPage(snapshot: Metals, room: Dp) {
    val hub = LocalHub.current
    var inspected by remember(snapshot) { mutableStateOf<Long?>(null) }
    var showHelp by remember { mutableStateOf(false) }
    if (showHelp) {
        AlertDialog(
            onDismissRequest = { showHelp = false },
            title = { Text("金银比 = 金价 ÷ 银价") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("按同一市场、同一时点的报价计算。比值为 80 时，1 克黄金与 80 克白银等值。")
                    Text(
                        if (snapshot.intraday) "分时涨跌幅以北京时间当日首笔报价为基准。"
                        else "国际行情采用伦敦收盘价，国内行情采用上海午盘基准价。涨跌幅以区间内各自的首笔报价为基准。",
                        color = secondary,
                    )
                }
            },
            confirmButton = { TextButton({ showHelp = false }) { Text("好") } },
        )
    }
    Column {
        fun inspection(market: Exchange) =
            inspected?.takeIf { tick ->
                !snapshot.intraday || market.lines.any { tick in it.prices }
            }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable { showHelp = true },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Asset("metals-ratio", Modifier.size(18.dp), secondary)
            Label("  金银比", 12, secondary, Modifier.weight(1f))
            snapshot.markets.forEach { city ->
                Label("    ${city.name}  ", 12, secondary)
                Label(
                    city.ratio(inspection(city) ?: city.latest?.time)?.f(2) ?: "—",
                    14,
                    weight = FontWeight.SemiBold,
                )
            }
        }
        snapshot.markets.forEach { market ->
            val inspectedTime = inspection(market)
            val london = !market.domestic
            Row(Modifier.padding(top = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Asset(
                    if (london) "metals-london" else "metals-shanghai",
                    Modifier.size(23.dp),
                    secondary,
                )
                Label("  ${market.name}  ", 16, weight = FontWeight.SemiBold)
                Label(if (london) "美元 / 盎司" else "人民币 / 克", 12, secondary, Modifier.weight(1f))
                val date =
                    inspectedTime?.let { t -> snapshot.timeline.find { it.time == t } }
                        ?: market.latest
                Label(date?.stamp?.replace("T", " ") ?: "—", 12, secondary)
            }
            if (!london && snapshot.intraday) Label("Au(T+D) · Ag(T+D) 延时", 11, secondary)
            Row(Modifier.padding(vertical = 7.dp), Arrangement.spacedBy(10.dp)) {
                market.lines.forEach { line ->
                    val value =
                        if (inspectedTime != null) line.prices[inspectedTime]?.price
                        else line.quotes.lastOrNull()?.price
                    Column(
                        Modifier.weight(1f).clickable(enabled = line.source != null) {
                            hub.open(line.source)
                        }
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                Modifier.size(8.dp)
                                    .background(if (line.gold) gold else silver, CircleShape)
                            )
                            Text(
                                " " + (if (london) "$" else "¥") + line.price(value),
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 17.sp,
                                maxLines = 1,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (value != null) Change(line.change(value))
                        }
                        Row(Modifier.fillMaxWidth().padding(top = 5.dp), Arrangement.SpaceBetween) {
                            line.stats.forEachIndexed { i, amount ->
                                Column {
                                    Text(
                                        listOf("高", "低", "均")[i],
                                        color = secondary,
                                        fontSize = 10.sp,
                                        lineHeight = 13.sp,
                                    )
                                    Text(line.price(amount), fontSize = 10.sp, lineHeight = 13.sp)
                                }
                            }
                        }
                    }
                }
            }
            Chart(
                snapshot,
                market,
                inspectedTime,
                maxOf(128.dp, (room - 394.dp - (if (snapshot.intraday) 20.dp else 0.dp)) / 2),
            ) {
                inspected = it
            }
        }
    }
}

@Composable
fun Change(amount: Double, modifier: Modifier = Modifier) {
    Text(
        " " + (if (amount > 0) "+" else "") + amount.f(2) + "%",
        modifier = modifier,
        color = if (amount > 0) up else if (amount < 0) down else secondary,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        maxLines = 1,
    )
}

@Composable
private fun Chart(
    snapshot: Metals,
    market: Exchange,
    selected: Long?,
    height: Dp,
    inspect: (Long?) -> Unit,
) {
    val ticks = remember(snapshot, market) { snapshot.axis(market) }
    if (ticks.isEmpty()) {
        Box(Modifier.fillMaxWidth().height(height), Alignment.Center) {
            Label("暂无报价", 14, secondary)
        }
        return
    }
    val changes =
        remember(market) {
            market.lines.flatMap { line -> line.quotes.map { line.change(it.price) } } + 0.0
        }
    val min = changes.min()
    val max = changes.max()
    val step =
        listOf(
                .01,
                .02,
                .05,
                .1,
                .2,
                .5,
                1.0,
                2.0,
                5.0,
                10.0,
                15.0,
                20.0,
                25.0,
                50.0,
                100.0,
                150.0,
                200.0,
                250.0,
                300.0,
                500.0,
                1000.0,
            )
            .find { it >= (max - min) / 3 } ?: ceil(max - min)
    val lower = if (min == max) -1 else floor(min / step + .24).toInt()
    val upper = if (min == max) 1 else ceil(max / step - .24).toInt()
    val bottom = min(min, lower * step)
    val span = max(max, upper * step) - bottom
    fun y(change: Double) = (.92 - (change - bottom) * .84 / span).toFloat()
    fun x(time: Long) = snapshot.x(time, ticks)
    fun nearest(fraction: Float) = ticks.minBy { abs(x(it.time) - fraction) }.time
    val lineColor = secondary
    BoxWithConstraints(
        Modifier.fillMaxWidth()
            .padding(end = 40.dp, bottom = 29.dp)
            .height(height)
            .pointerInput(snapshot, selected) {
                detectTapGestures { point ->
                    val tick = nearest(point.x / size.width)
                    inspect(if (tick == selected) null else tick)
                }
            }
            .pointerInput(snapshot) {
                detectDragGesturesAfterLongPress(
                    onDragStart = { inspect(nearest(it.x / size.width)) }
                ) { change, _ ->
                    change.consume()
                    inspect(nearest(change.position.x / size.width))
                }
            }
    ) {
        val w = maxWidth
        Canvas(Modifier.fillMaxSize()) {
            for (n in lower..upper) {
                val h = size.height * y(n * step)
                drawLine(
                    lineColor.copy(.30f),
                    Offset(0f, h),
                    Offset(size.width, h),
                    1.dp.toPx(),
                    pathEffect =
                        if (n == 0) null else PathEffect.dashPathEffect(floatArrayOf(8f, 8f)),
                )
            }
            market.lines.forEach { line ->
                val tint = if (line.gold) gold else silver
                fun point(quote: Quote) =
                    Offset(x(quote.time) * size.width, y(line.change(quote.price)) * size.height)
                val path = Path()
                line.quotes.forEachIndexed { i, q ->
                    val p = point(q)
                    if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
                }
                drawPath(path, tint, style = Stroke(1.8.dp.toPx()))
                (if (selected == null) line.quotes.lastOrNull() else line.prices[selected])?.let {
                    drawCircle(tint, 3.3.dp.toPx(), point(it))
                }
            }
            if (selected != null) {
                val x = x(selected) * size.width
                drawLine(
                    lineColor,
                    Offset(x, 0f),
                    Offset(x, size.height),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(9f, 9f)),
                )
            }
        }
        for (n in lower..upper) Label(
            (n * step).f(if (step < 1) 2 else 0) + "%",
            10,
            secondary,
            Modifier.offset(w + 5.dp, height * y(n * step) - 7.dp),
        )
        val labels =
            if (selected != null) listOf(ticks.first { it.time == selected })
            else (0..3).map { part -> ticks.minBy { abs(x(it.time) - part / 3f) } }.distinct()
        labels.forEach { q ->
            val label =
                when (snapshot.period) {
                    "ALL" -> q.stamp.take(4)
                    "1D" -> q.stamp.takeLast(5)
                    "1Y" -> q.stamp.take(7)
                    else -> q.stamp.takeLast(5).replace('-', '/')
                }
            Label(
                label,
                10,
                if (selected != null) Color.White else secondary,
                Modifier.offset((w * x(q.time) - 21.dp).coerceIn(0.dp, w - 42.dp), height + 2.dp)
                    .width(44.dp)
                    .background(
                        if (selected == null) Color.Transparent else selection,
                        RoundedCornerShape(4.dp),
                    ),
                align = TextAlign.Center,
            )
        }
    }
}

data class Tile(val x: Int, val y: Int, val w: Int, val h: Int)

fun stockTiles(weights: List<Double>, rect: Tile): List<Tile> {
    if (weights.isEmpty()) return emptyList()
    if (weights.size == 1) return listOf(rect)
    val total = weights.sum()
    var i = 1
    var sum = weights.first()
    while (i < weights.lastIndex && sum < total / 2) sum += weights[i++]
    val dx = if (rect.w > rect.h) (rect.w * sum / total).toInt() else 0
    val dy = if (rect.w <= rect.h) (rect.h * sum / total).toInt() else 0
    val first =
        rect.copy(w = if (rect.w > rect.h) dx else rect.w, h = if (rect.w <= rect.h) dy else rect.h)
    val last = Tile(rect.x + dx, rect.y + dy, rect.w - dx, rect.h - dy)
    return stockTiles(weights.take(i), first) + stockTiles(weights.drop(i), last)
}

@Composable
fun Heatmap(data: List<Json>, height: Dp, preview: Boolean = false) {
    val hub = LocalHub.current
    if (data.isEmpty()) {
        EmptyFeed()
        return
    }
    val weights =
        remember(data) { data.map { max(1.0, it.optJSONArray("value")?.optDouble(0, 1.0) ?: 1.0) } }
    val palette =
        if (dark)
            listOf(
                0xff2c5d49,
                0xff214439,
                0xff1d312c,
                0xff2b2d31,
                0xff362127,
                0xff4d282f,
                0xff6d323c,
            )
        else
            listOf(
                0xffceeadb,
                0xffe2f2e9,
                0xfff0f9f4,
                0xffe1e5e9,
                0xfffff0f2,
                0xffffe4e6,
                0xfffed0d5,
            )
    Column(Modifier.fillMaxWidth().height(height)) {
        if (!preview) {
            val whenUpdated =
                dateLabel(data.first().text("acquisitionTime"), "yyyy/MM/dd HH:mm", beijing)
            Label(
                "*更新于 $whenUpdated 北京",
                12,
                secondary,
                Modifier.fillMaxWidth().padding(vertical = 12.dp),
                align = TextAlign.End,
            )
        }
        Layout(
            content = {
                data.forEach { row ->
                    val numbers = row.optJSONArray("value")
                    val text = numbers?.optString(numbers.length() - 1).orEmpty()
                    val change = text.toDoubleOrNull() ?: 0.0
                    val band =
                        when {
                            change < -3 -> 0
                            change < -1 -> 1
                            change < 0 -> 2
                            change == 0.0 -> 3
                            change <= 1 -> 4
                            change <= 3 -> 5
                            else -> 6
                        }
                    Column(
                        Modifier.padding(1.5.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(Color(palette[band]))
                            .clickable(enabled = row.url != null) { hub.open(row.url) },
                        Arrangement.Center,
                        Alignment.CenterHorizontally,
                    ) {
                        Label(row.title, 11, weight = FontWeight.Medium, lines = 1)
                        Label(
                            if (text.isEmpty()) "—" else "$text%",
                            11,
                            when {
                                change > 0 -> if (dark) Color(0xffff9994) else Color(0xffb32b29)
                                change < 0 -> if (dark) Color(0xff7de0b0) else Color(0xff266e3b)
                                else -> secondary
                            },
                            lines = 1,
                        )
                    }
                }
            },
            modifier = Modifier.fillMaxSize(),
        ) { children, bounds ->
            val tiles = stockTiles(weights, Tile(0, 0, bounds.maxWidth, bounds.maxHeight))
            val measured =
                children.zip(tiles).map { (child, tile) ->
                    child.measure(Constraints.fixed(tile.w, tile.h))
                }
            layout(bounds.maxWidth, bounds.maxHeight) {
                measured.forEachIndexed { i, view -> view.place(tiles[i].x, tiles[i].y) }
            }
        }
    }
}
