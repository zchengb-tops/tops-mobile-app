@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.zIndex
import kotlin.math.roundToInt
import kotlinx.coroutines.*

fun Hub.defaultOverview() =
    Overview(hiddenChannels = channels.filterNot { it.rss || it.enabled }.map { it.id }.toSet())

fun Hub.currentOverview() = account.overview ?: defaultOverview()

fun LazyListScope.overviewRows(hub: Hub, settings: Overview, retry: () -> Unit) {
    var hasContent = false
    for (section in settings.order) {
        if (section in settings.hidden) continue
        val sources = settings.sources(section, hub.channels).filter(settings::includes)
        if (sources.isEmpty()) continue
        if (settings.showSectionTitles)
            item {
                Label(
                    section,
                    23,
                    modifier = Modifier.padding(top = 20.dp, bottom = 4.dp),
                    weight = FontWeight.Bold,
                )
            }
        for (source in sources) {
            val data = hub.feeds[source.key]
            val code = source.code
            val rows = data?.rows("items").orEmpty()
            val articles = code in listOf("36kr", "sspai", "nnGroup")
            val key =
                when (code) {
                    "preciousMetals" -> "metals:1D"
                    "polymarket" -> "overviewMarkets"
                    else -> source.key
                }
            val failed = hub.failures[key] == true
            val available =
                when (code) {
                    "preciousMetals" -> hub.metals["1D"] != null
                    "polymarket" -> !hub.overviewEvents.isNullOrEmpty()
                    "github",
                    "codexRadar",
                    "artificialAnalysis" -> data != null
                    else -> rows.isNotEmpty()
                }
            if (!available && !failed) continue
            hasContent = true
            if (!articles || !available) item { Source(source) }
            if (failed)
                item {
                    if (available) Retry(retry)
                    else TextButton(onClick = retry) { Label("加载失败，点击重试", 13, orange) }
                }
            if (!available) continue
            when (code) {
                "stock" -> item { Heatmap(rows.take(12), 240.dp, true) }
                "preciousMetals" ->
                    item {
                        hub.metals["1D"]?.markets?.forEach { market ->
                            market.lines.forEach { line ->
                                val quote = line.quotes.lastOrNull()
                                if (quote != null)
                                    Row(
                                        Modifier.fillMaxWidth()
                                            .clickable(enabled = line.source != null) {
                                                hub.open(line.source)
                                            }
                                            .padding(vertical = 9.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Column(Modifier.weight(1f)) {
                                            Label(
                                                market.name +
                                                    (if (line.gold) "黄金" else "白银") +
                                                    " / " +
                                                    market.unit,
                                                14,
                                            )
                                            Label(
                                                quote.stamp.replace("T", " ") +
                                                    (if (market.domestic) " T+D 延时" else ""),
                                                11,
                                                secondary,
                                            )
                                        }
                                        Label(
                                            market.currency + line.price(quote.price),
                                            15,
                                            weight = FontWeight.SemiBold,
                                        )
                                        Change(line.change(quote.price))
                                    }
                            }
                        }
                    }
                "polymarket" -> items(hub.overviewEvents.orEmpty().take(3)) { EventRow(it, true) }
                "artificialAnalysis" -> item { Analysis(data!!, true) }
                "codexRadar" -> item { Radar(data!!, true) }
                "github" ->
                    itemsIndexed(
                        data!!
                            .obj("daily")
                            .rows("items")
                            .filter { it.url != null && it.title.isNotBlank() }
                            .take(4)
                    ) { i, row ->
                        RepoRow(row, i)
                    }
                "arena" ->
                    itemsIndexed(rows.filter { it.props.text("section") == "rank" }.take(4)) {
                        i,
                        row ->
                        ArenaRow(row, i)
                    }
                "rss" -> {
                    val stories = rows.filter { it.url != null }.distinctBy { it.url }.take(5)
                    val origin = data?.text("originLink")?.web() ?: source.feed
                    val covers = stories.mapNotNull { it.thumbnail(origin) }.distinct()
                    val images = covers.size == stories.size
                    itemsIndexed(stories.take(if (images) 3 else 5)) { i, row ->
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 40.dp).clickable {
                                hub.open(row.url)
                            },
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            if (images)
                                Artwork(
                                    row.thumbnail(origin),
                                    Modifier.padding(end = 10.dp, top = 6.dp, bottom = 6.dp)
                                        .width(112.dp)
                                        .aspectRatio(1.5f),
                                )
                            else Rank(i)
                            Label(row.title, 15, lines = if (images) 2 else 1)
                        }
                    }
                }
                else -> {
                    val items =
                        if (code == "xiaoyuzhou")
                            rows.filter { it.text("trendType") == "最热榜" }.ifEmpty { rows }
                        else rows
                    val count = if (code in listOf("sina", "tiobe")) 5 else 4
                    itemsIndexed(items.take(count)) { i, row ->
                        FeedRow(source, row, i, overview = true)
                    }
                }
            }
            item { Spacer(Modifier.height(12.dp)) }
        }
    }
    if (!hasContent) item { if (hub.refreshing) Busy() else EmptyFeed() }
}

@Composable
fun SortHandle(
    list: LazyListState,
    id: String,
    keys: List<String>,
    move: (Int, Int) -> Unit,
    offset: (Float) -> Unit,
) {
    val latest by rememberUpdatedState(move)
    val order by rememberUpdatedState(keys)
    val adjust by rememberUpdatedState(offset)
    val scope = rememberCoroutineScope()
    Box(
        Modifier.size(44.dp)
            .semantics {
                contentDescription = "拖动排序"
                customActions =
                    listOf(
                        CustomAccessibilityAction("上移") {
                            val i = order.indexOf(id)
                            if (i > 0) latest(i, i - 1)
                            i > 0
                        },
                        CustomAccessibilityAction("下移") {
                            val i = order.indexOf(id)
                            if (i in 0 until order.lastIndex) latest(i, i + 1)
                            i in 0 until order.lastIndex
                        },
                    )
            }
            .pointerInput(id, list) {
                var center = 0f
                var waitingFor = -1
                detectDragGestures(
                    onDragStart = {
                        val row = list.layoutInfo.visibleItemsInfo.find { it.key == id }
                        center = (row?.offset ?: 0) + (row?.size ?: 0) / 2f
                        waitingFor = -1
                    },
                    onDragEnd = { adjust(0f) },
                    onDragCancel = { adjust(0f) },
                ) { event, delta ->
                    event.consume()
                    center += delta.y
                    val layout = list.layoutInfo
                    val current =
                        layout.visibleItemsInfo.find { it.key == id } ?: return@detectDragGestures
                    val from = order.indexOf(id)
                    if (from < 0 || waitingFor >= 0 && current.index != waitingFor)
                        return@detectDragGestures
                    waitingFor = -1
                    adjust(center - current.offset - current.size / 2)
                    val target =
                        layout.visibleItemsInfo.find {
                            it.key != id &&
                                it.key in order &&
                                center >= it.offset &&
                                center <= it.offset + it.size
                        }
                    if (target != null) {
                        val dest = order.indexOf(target.key)
                        if (dest >= 0) {
                            waitingFor = target.index
                            latest(from, dest)
                            adjust(center - target.offset - current.size / 2)
                        }
                    }
                    val edge = 42.dp.toPx()
                    val scroll =
                        when {
                            center > layout.viewportEndOffset - edge -> edge * .2f
                            center < layout.viewportStartOffset + edge -> -edge * .2f
                            else -> 0f
                        }
                    if (scroll != 0f) scope.launch { list.scrollBy(scroll) }
                }
            },
        Alignment.Center,
    ) {
        Ion(0xee2b, 24, secondary)
    }
}

fun <T> List<T>.move(from: Int, to: Int) = toMutableList().apply { add(to, removeAt(from)) }

@Composable
fun OverviewEditor() {
    val hub = LocalHub.current
    val account = hub.account
    var draft by remember(account.owner, account.overview) { mutableStateOf(hub.currentOverview()) }
    var preview by remember { mutableStateOf(false) }
    val list = rememberLazyListState()
    val valid =
        draft.order.any { section ->
            section !in draft.hidden && draft.sources(section, hub.channels).any(draft::includes)
        }
    Panel(
        if (preview) "总览预览" else "个性化总览",
        { hub.editor = false },
        actions = {
            Action(if (preview) 0xed8c else 0xebeb, if (preview) "继续编辑" else "预览") {
                preview = !preview
            }
            IconButton(
                {
                    account.saveOverview(draft)
                    hub.editor = false
                },
                modifier = Modifier.semantics { contentDescription = "保存总览" },
                enabled = valid && draft != hub.currentOverview(),
            ) {
                Ion(0xeb1e, 23, if (valid && draft != hub.currentOverview()) ink else secondary)
            }
        },
    ) {
        if (preview) {
            LaunchedEffect(draft) { hub.loadOverview(draft) }
            LazyColumn(Modifier.fillMaxHeight(.85f)) {
                overviewRows(hub, draft) {
                    hub.refresh()
                    hub.scope.launch { hub.loadOverview(draft, true) }
                }
            }
        } else
            LazyColumn(Modifier.fillMaxHeight(.85f), state = list) {
                item {
                    account.conflict?.let { (_, version) ->
                        Label("云端总览已更新", 16, orange)
                        Row {
                            TextButton({ account.useCloud() }) { Text("使用云端") }
                            TextButton({ account.reconcile(version) }) { Text("保留本机") }
                        }
                    }
                    if (account.syncFailed)
                        TextButton({ account.reconcile() }) { Text("总览同步失败，重试") }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Label("显示分组标题", modifier = Modifier.weight(1f))
                        Toggle(draft.showSectionTitles) {
                            draft = draft.copy(showSectionTitles = it)
                        }
                    }
                    Label("内容与顺序", 13, secondary, Modifier.padding(vertical = 14.dp))
                }
                items(draft.order, key = { it }) { section ->
                    var expanded by rememberSaveable { mutableStateOf(false) }
                    var offset by remember { mutableFloatStateOf(0f) }
                    val sources = draft.sources(section, hub.channels)
                    Column(
                        Modifier.zIndex(if (offset != 0f) 1f else 0f)
                            .offset { IntOffset(0, offset.roundToInt()) }
                            .background(page)
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Action(if (expanded) 0xeb33 else 0xeb3c, "展开$section") {
                                expanded = !expanded
                            }
                            Column(Modifier.weight(1f).clickable { expanded = !expanded }) {
                                Label(section, 16, weight = FontWeight.Medium)
                                Label(
                                    if (section in draft.hidden) "已隐藏"
                                    else "已选 ${sources.count(draft::includes)}",
                                    12,
                                    secondary,
                                )
                            }
                            Toggle(section !in draft.hidden) {
                                draft =
                                    draft.copy(
                                        hidden =
                                            if (it) draft.hidden - section
                                            else draft.hidden + section
                                    )
                            }
                            SortHandle(
                                list,
                                section,
                                draft.order,
                                { from, to ->
                                    draft = draft.copy(order = draft.order.move(from, to))
                                },
                            ) {
                                offset = it
                            }
                        }
                        AnimatedVisibility(expanded) {
                            Column(Modifier.padding(start = 38.dp)) {
                                if (sources.isEmpty()) Label("暂无频道", 14, secondary)
                                sources.forEach { source ->
                                    Row(
                                        Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable {
                                            draft = draft.toggle(source)
                                        },
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Logo(source)
                                        Label(
                                            source.title,
                                            15,
                                            modifier =
                                                Modifier.weight(1f).padding(horizontal = 8.dp),
                                        )
                                        if (!source.enabled) Label("未启用", 12, secondary)
                                        Checkbox(draft.includes(source), null)
                                    }
                                }
                            }
                        }
                        HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    }
                }
                item {
                    if (!valid) Label("请至少保留一个可用频道", 13, up)
                    TextButton({ draft = hub.defaultOverview() }) { Text("恢复默认") }
                }
            }
    }
}
