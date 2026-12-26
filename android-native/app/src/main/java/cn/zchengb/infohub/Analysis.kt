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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import kotlin.math.*
import kotlinx.coroutines.*

private val purple = Color(0xff7951ef)
private val names = listOf("智能指数", "输出速度", "任务成本")

private fun axisCeiling(maximum: Double, count: Int): Double {
    val interval = max(maximum, .01) / count
    val magnitude = 10.0.pow(floor(log10(interval)))
    val step =
        listOf(1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0).firstOrNull {
            it * magnitude >= interval
        } ?: 10.0
    return max(step * magnitude * count, maximum)
}

private fun budgetOptions(models: List<Model>): List<Double> {
    val prices = models.mapNotNull { it.readings["cost"]?.value }
    val max = prices.maxOrNull() ?: return emptyList()
    var previous = 0
    return listOf(.25, .4, .6, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0).filter { limit
        ->
        val count = prices.count { it <= limit }
        (limit < max && count > previous).also { previous = count }
    }
}

@Composable
fun Analysis(feed: Json, preview: Boolean = false) {
    val hub = LocalHub.current
    val models = remember(feed) { benchmark(feed) }
    var chosen by rememberSaveable { mutableStateOf("") }
    var budget by rememberSaveable { mutableStateOf<Double?>(null) }
    var menu by remember { mutableStateOf(false) }
    var details by remember { mutableStateOf(false) }
    val visible =
        models.filter { model ->
            budget == null || model.readings["cost"]?.let { it.value <= budget!! } == true
        }
    val selected = visible.find { it.name == chosen } ?: visible.firstOrNull()
    if (!preview) {
        Heading(
            "AI Model Benchmark",
            "来自 Artificial Analysis · 智能、速度与成本",
            "https://artificialanalysis.ai/",
            "channel-artificialAnalysis",
        )
        Row(
            Modifier.fillMaxWidth().padding(vertical = 6.dp),
            Arrangement.SpaceBetween,
            Alignment.CenterVertically,
        ) {
            Label("智能指数 ↑", 14, weight = FontWeight.SemiBold)
            Box {
                Label(
                    budget?.let { "≤ $" + it.f(2) + "  ﹀" } ?: "不限预算  ﹀",
                    12,
                    modifier =
                        Modifier.clip(CircleShape)
                            .background(faint)
                            .clickable { menu = true }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                )
                DropdownMenu(
                    menu,
                    { menu = false },
                    containerColor = MaterialTheme.colorScheme.surfaceContainer,
                ) {
                    (listOf<Double?>(null) + budgetOptions(models)).forEach { limit ->
                        DropdownMenuItem(
                            text = { Text(limit?.let { "≤ $" + it.f(2) } ?: "不限预算") },
                            onClick = {
                                budget = limit
                                menu = false
                            },
                        )
                    }
                }
            }
        }
    }
    CostPlot(models, visible, selected) { chosen = it.name }
    if (preview) return
    if (selected != null) {
        Column(
            Modifier.fillMaxWidth()
                .padding(vertical = 14.dp)
                .clip(RoundedCornerShape(15.dp))
                .background(faint)
                .clickable { details = true }
                .padding(15.dp),
            Arrangement.spacedBy(12.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Provider(selected.name)
                Label(
                    selected.name,
                    16,
                    modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
                    weight = FontWeight.SemiBold,
                )
                Ion(0xeb3c, 16, secondary)
            }
            Readings(selected, false)
        }
        if (details)
            Panel(selected.name, { details = false }) {
                Column(Modifier.padding(vertical = 20.dp), Arrangement.spacedBy(20.dp)) {
                    Readings(selected, true)
                    selected.url?.let { url ->
                        TextButton({
                            details = false
                            hub.open(url)
                        }) {
                            Text("查看原始报告 ↗")
                        }
                    }
                }
            }
    }
    Row(Modifier.padding(vertical = 6.dp)) {
        Label("模型 · ${visible.size}", 11, secondary, Modifier.weight(1f))
        listOf("智能指数", "tokens/s", "USD/次").forEach {
            Label(it, 10, secondary, Modifier.width(59.dp), align = TextAlign.End)
        }
    }
    visible.forEach { model ->
        HorizontalDivider(thickness = .5.dp)
        val current = selected == model
        Row(
            Modifier.fillMaxWidth().clickable { chosen = model.name }.padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Provider(model.name, 17)
            Label(
                model.name,
                13,
                if (current) purple else ink,
                Modifier.weight(1f).padding(start = 6.dp),
                FontWeight.Medium,
            )
            metrics.forEach { key ->
                Column(
                    Modifier.width(59.dp).padding(start = 6.dp),
                    horizontalAlignment = Alignment.End,
                ) {
                    Label(model.format(key), 12, lines = 1)
                    Box(
                        Modifier.padding(top = 5.dp)
                            .fillMaxWidth()
                            .height(3.dp)
                            .background(faint, CircleShape)
                    ) {
                        Box(
                            Modifier.fillMaxHeight()
                                .fillMaxWidth(model.readings[key]?.fraction ?: 0f)
                                .background(if (current) purple else purple.copy(.32f), CircleShape)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Readings(model: Model, ranks: Boolean) {
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
        metrics.forEachIndexed { i, key ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Label(names[i], 12, secondary)
                Label(model.format(key), 18, weight = FontWeight.SemiBold)
                if (ranks)
                    Label(model.readings[key]?.let { "第 ${it.rank} 名" } ?: "—", 12, secondary)
            }
        }
    }
}

@Composable
private fun CostPlot(
    models: List<Model>,
    visible: List<Model>,
    selected: Model?,
    choose: (Model) -> Unit,
) {
    val points = models.filter { "cost" in it.readings && "intelligence" in it.readings }
    if (points.isEmpty()) return
    val xMax = axisCeiling(points.maxOf { it.readings.getValue("cost").value }, 5)
    val min = floor(points.minOf { it.readings.getValue("intelligence").value } / 10) * 10
    val range =
        axisCeiling(max(10.0, points.maxOf { it.readings.getValue("intelligence").value } - min), 4)
    val line = secondary.copy(.23f)
    BoxWithConstraints(
        Modifier.fillMaxWidth()
            .height(268.dp)
            .padding(start = 29.dp, end = 14.dp, top = 17.dp, bottom = 30.dp)
            .background(Brush.linearGradient(listOf(purple.copy(.06f), Color.Transparent)))
    ) {
        val width = maxWidth
        val height = maxHeight
        Canvas(Modifier.fillMaxSize()) {
            val dash = PathEffect.dashPathEffect(floatArrayOf(7f, 7f))
            for (i in 0..5) {
                val x = size.width * i / 5
                drawLine(line, Offset(x, 0f), Offset(x, size.height), pathEffect = dash)
            }
            for (i in 0..4) {
                val y = size.height * i / 4
                drawLine(line, Offset(0f, y), Offset(size.width, y), pathEffect = dash)
            }
        }
        repeat(6) { i ->
            Label(
                (xMax * i / 5).f(if (xMax < 5) 2 else 0),
                10,
                secondary,
                Modifier.offset(width * (i / 5f) - 10.dp, height + 6.dp),
            )
        }
        repeat(5) { i ->
            Label(
                (min + range * (4 - i) / 4).f(0),
                10,
                secondary,
                Modifier.offset((-27).dp, height * (i / 4f) - 7.dp),
            )
        }
        val centers =
            remember(width, height, points) {
                val taken = mutableListOf<Offset>()
                points.associateWith { model ->
                    val x = (model.readings.getValue("cost").value / xMax).toFloat() * width.value
                    val y =
                        (1 - (model.readings.getValue("intelligence").value - min) / range)
                            .toFloat() * height.value
                    val anchor = Offset(x, y)
                    val center =
                        (0..80)
                            .asSequence()
                            .map { step ->
                                val r = sqrt(step.toFloat()) * 9f
                                Offset(
                                    (x + cos(step * 2.4f) * r).coerceIn(0f, width.value),
                                    (y + sin(step * 2.4f) * r).coerceIn(0f, height.value),
                                )
                            }
                            .firstOrNull { pos -> taken.none { (pos - it).getDistance() < 27f } }
                            ?: anchor
                    taken.add(center)
                    anchor to center
                }
            }
        centers.forEach { (model, pair) ->
            val (origin, point) = pair
            val enabled = model in visible
            val current = model == selected
            if (origin != point)
                Canvas(Modifier.fillMaxSize()) {
                    drawLine(line, origin * density, point * density, 1.dp.toPx())
                    drawCircle(line, 2.dp.toPx(), origin * density)
                }
            val scale by
                animateFloatAsState(
                    if (current) 1.22f else 1f,
                    spring(.82f, 440f),
                    label = "Selected model",
                )
            Box(
                Modifier.offset(point.x.dp - 13.dp, point.y.dp - 13.dp)
                    .size(26.dp)
                    .scale(scale)
                    .alpha(if (enabled) 1f else .21f)
                    .shadow(3.dp, CircleShape)
                    .background(page, CircleShape)
                    .border(
                        if (current) 2.dp else .5.dp,
                        if (current) purple else line,
                        CircleShape,
                    )
                    .clickable(enabled = enabled) { choose(model) }
                    .semantics { contentDescription = model.name },
                Alignment.Center,
            ) {
                Provider(model.name, 15)
            }
        }
    }
    Label("每次任务成本（USD）", 11, secondary, Modifier.fillMaxWidth(), align = TextAlign.Center)
}
