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
import androidx.compose.foundation.pager.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.unit.lerp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.drop

@Composable
fun Discover() {
    val hub = LocalHub.current
    val channels = hub.enabled
    if (channels.isEmpty()) {
        Box(Modifier.fillMaxSize(), Alignment.Center) {
            if (hub.refreshing || hub.channels.isEmpty()) CircularProgressIndicator()
            else TextButton({ hub.tab = 1 }) { Label("前往订阅，开启频道") }
        }
        return
    }
    key(channels.map { it.id }) {
        val index = channels.indexOfFirst { it.id == hub.selected }.coerceAtLeast(0)
        val pager = rememberPagerState(index) { channels.size }
        LaunchedEffect(hub.selected) {
            if (pager.currentPage != index || pager.isScrollInProgress)
                pager.animateScrollToPage(index, animationSpec = spring(1f, 440f))
        }
        LaunchedEffect(pager) {
            // Wait for the actual end of a fling before committing its channel.
            snapshotFlow { if (pager.isScrollInProgress) null else pager.currentPage }
                .drop(1)
                .collect { settled ->
                    val target = settled?.let { channels.getOrNull(it) } ?: return@collect
                    if (hub.selected != target.id) hub.select(target.id)
                }
        }
        Column(Modifier.fillMaxSize()) {
            Rail(channels, pager) { hub.select(it) }
            HorizontalPager(
                pager,
                Modifier.fillMaxSize().testTag("channels"),
                key = { channels[it].id },
            ) { i ->
                Feed(
                    channels[i],
                    !pager.isScrollInProgress && pager.currentPage == i && hub.article == null,
                )
            }
        }
    }
}

@Composable
private fun Rail(channels: List<Channel>, pager: PagerState, select: (String) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val measure = rememberTextMeasurer()
    val density = LocalDensity.current
    val style = TextStyle(fontSize = 14.sp)
    val widths =
        remember(channels, measure, density) {
            channels.map {
                with(density) { measure.measure(it.title, style).size.width.toDp() + 50.dp }
            }
        }
    val starts = remember(widths) { widths.runningFold(0.dp) { x, w -> x + w } }
    val scroll = rememberScrollState()
    Glass(Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 10.dp).fillMaxWidth()) {
        Row(Modifier.padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
            BoxWithConstraints(Modifier.weight(1f).clip(CircleShape)) {
                val viewport = maxWidth
                val position =
                    (pager.currentPage + pager.currentPageOffsetFraction).coerceIn(
                        0f,
                        channels.lastIndex.toFloat(),
                    )
                val current = position.toInt()
                val next = (current + 1).coerceAtMost(channels.lastIndex)
                val offset = lerp(starts[current], starts[next], position - current)
                val width = lerp(widths[current], widths[next], position - current)
                LaunchedEffect(pager.currentPage, viewport) {
                    val i = pager.currentPage
                    val target = starts[i] + (widths[i] - viewport) / 2
                    scroll.animateScrollTo(
                        with(density) { target.roundToPx() }.coerceIn(0, scroll.maxValue),
                        spring(1f, 440f),
                    )
                }
                Box(Modifier.horizontalScroll(scroll)) {
                    Box(
                        Modifier.offset(x = offset + 4.dp, y = 3.dp)
                            .size(width - 8.dp, 38.dp)
                            .background(selection, CircleShape)
                    )
                    Row {
                        channels.forEachIndexed { i, channel ->
                            val active = i == pager.currentPage
                            Row(
                                Modifier.width(widths[i])
                                    .height(44.dp)
                                    .clip(CircleShape)
                                    .clickable { select(channel.id) }
                                    .semantics { selected = active },
                                Arrangement.Center,
                                Alignment.CenterVertically,
                            ) {
                                Logo(channel, 20, active)
                                Spacer(Modifier.width(6.dp))
                                Text(
                                    channel.title,
                                    style = style,
                                    color = if (active) Color.White else ink,
                                    maxLines = 1,
                                )
                            }
                        }
                    }
                }
            }
            Box {
                Action(0xebcf, "更多频道") { menu = true }
                DropdownMenu(
                    menu,
                    { menu = false },
                    Modifier.heightIn(max = 460.dp).width(228.dp),
                    containerColor = MaterialTheme.colorScheme.surfaceContainer,
                ) {
                    channels.forEachIndexed { i, channel ->
                        DropdownMenuItem(
                            text = {
                                Text(channel.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            },
                            leadingIcon = { Logo(channel) },
                            trailingIcon = { if (pager.currentPage == i) Ion(0xeb1e) },
                            onClick = {
                                menu = false
                                select(channel.id)
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun Failed(retry: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().heightIn(min = 270.dp).clickable(onClick = retry),
        Arrangement.Center,
        Alignment.CenterHorizontally,
    ) {
        Asset("InfoHubLogo", Modifier.size(72.dp))
        Label(
            "Oops, 加载失败",
            20,
            modifier = Modifier.padding(top = 12.dp),
            weight = FontWeight.Medium,
        )
        Row(Modifier.padding(top = 8.dp)) {
            Label("请检查网络或 ", 14, secondary)
            Label("点击重试", 14, orange)
        }
    }
}

@Composable
fun Retry(action: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(onClick = action),
        Arrangement.Center,
        Alignment.CenterVertically,
    ) {
        Label("更新失败，已保留上次内容  ", 12, secondary)
        Label("重新加载", 12, orange)
    }
}

@Composable
fun Busy(height: Dp = 210.dp) {
    Box(Modifier.fillMaxWidth().height(height), Alignment.Center) {
        CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
    }
}

@Composable
private fun Feed(channel: Channel, active: Boolean) {
    val hub = LocalHub.current
    val footer = LocalFooter.current
    val density = LocalDensity.current
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val code = channel.code
    val settings = hub.currentOverview()
    val feed = hub.feeds[channel.key]
    val poly = hub.predictions
    var period by rememberSaveable { mutableStateOf("1M") }
    var cards by
        rememberSaveable(channel.id) {
            mutableStateOf(hub.account.local("cards.${channel.id}") == "true")
        }
    var headerHeightPx by remember { mutableIntStateOf(0) }
    val snapshot = if (code == "preciousMetals") hub.metals[period] else null
    val ready =
        when (code) {
            "preciousMetals" -> snapshot != null
            "polymarket" -> poly.events != null
            "featured" -> true
            else -> feed != null
        }
    val failed =
        when (code) {
            "preciousMetals" -> hub.failures["metals:$period"] == true
            "polymarket" -> poly.failed == Predictions.Page.FIRST
            else -> hub.failures[channel.key] == true
        }
    val lifecycle = LocalLifecycleOwner.current
    LaunchedEffect(active, code, period, poly.category, settings, lifecycle) {
        if (!active) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            when (code) {
                "featured" -> hub.loadOverview(settings)
                "preciousMetals" -> {
                    hub.loadMetals(period)
                    while (period == "1D") {
                        delay(60000)
                        hub.loadMetals(period, true)
                    }
                }
                "polymarket" -> if (poly.events == null && poly.failed == null) poly.fetch()
            }
        }
    }
    // Overview preloads and the one-minute quote timer should not cover the first row.
    var requestedRefresh by remember { mutableStateOf(false) }
    val reload: () -> Unit = {
        if (code == "featured" || code == "preciousMetals") requestedRefresh = true
        when (code) {
            "preciousMetals" -> hub.loadMetals(period, true)
            "polymarket" -> hub.scope.launch { poly.fetch() }
            "featured" -> {
                hub.refresh()
                hub.loadOverview(settings, true)
            }
            "rss" -> hub.scope.launch { hub.refreshRss() }
            else -> hub.refresh()
        }
    }
    val loading =
        when (code) {
            "preciousMetals" -> hub.fetchingMetals[period] == true
            "polymarket" -> poly.loading == Predictions.Page.FIRST
            "featured" ->
                hub.refreshing || hub.loadingOverviewEvents || hub.fetchingMetals["1D"] == true
            else -> hub.refreshing
        }
    if (requestedRefresh && !loading) LaunchedEffect(Unit) { requestedRefresh = false }
    val showRefresh =
        when (code) {
            "featured",
            "preciousMetals" -> requestedRefresh && loading
            else -> loading
        }
    val showTop by remember {
        derivedStateOf {
            val info = list.layoutInfo.visibleItemsInfo
            val average = if (info.isEmpty()) 0 else info.sumOf { it.size } / info.size
            list.firstVisibleItemIndex * average + list.firstVisibleItemScrollOffset >
                with(density) { 240.dp.roundToPx() }
        }
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val room = maxOf(280.dp, maxHeight - footer)
        val atTop by remember { derivedStateOf { list.firstVisibleItemIndex == 0 } }
        PullToRefreshBox(showRefresh && atTop && ready, reload, Modifier.fillMaxSize()) {
            LazyColumn(
                Modifier.fillMaxSize(),
                state = list,
                contentPadding =
                    PaddingValues(
                        start = 18.dp,
                        end = 18.dp,
                        bottom =
                            footer + if (code in setOf("stock", "preciousMetals")) 0.dp else 16.dp,
                    ),
            ) {
                // After the first page, keep the controls in place while changing filters.
                if (
                    (code == "preciousMetals" || code == "polymarket") &&
                        (ready || headerHeightPx > 0)
                ) {
                    item {
                        Column(Modifier.onSizeChanged { headerHeightPx = it.height }) {
                            if (code == "preciousMetals") {
                                MetalsHeader(period, snapshot) { period = it }
                            } else {
                                PredictionHeader(poly) { category ->
                                    poly.select(category)
                                    hub.save("category", category)
                                    list.requestScrollToItem(0)
                                }
                            }
                        }
                    }
                }
                if (!ready) {
                    item {
                        val height = room - with(density) { headerHeightPx.toDp() }
                        Box(
                            Modifier.fillMaxWidth().height(height.coerceAtLeast(270.dp)),
                            Alignment.Center,
                        ) {
                            if (!loading && failed) Failed(reload) else Busy()
                        }
                    }
                    return@LazyColumn
                }
                if (failed && !loading) item { Retry(reload) }
                when {
                    code == "featured" -> overviewRows(hub, settings, reload)
                    snapshot != null -> item { MetalsPage(snapshot, room) }
                    code == "polymarket" -> predictionRows(poly, scope, active)
                    feed != null -> {
                        when (code) {
                            "artificialAnalysis" -> item { Analysis(feed) }
                            "codexRadar" -> item { Radar(feed) }
                            "github" -> item { Github(feed, reload) }
                            "arena" -> item { Arena(feed) }
                            "stock" -> item { Heatmap(feed.rows("items"), room) }
                            else -> {
                                if (code == "tiobe") item { TiobeHeader() }
                                if (code == "applePodcasts")
                                    item {
                                        Label(
                                            "中国区热门单集",
                                            14,
                                            secondary,
                                            Modifier.padding(vertical = 14.dp),
                                        )
                                    }
                                val rows = feed.rows("items")
                                if (rows.isEmpty()) item { EmptyFeed() }
                                val sameDate = channel.rss && rows.sameDay()
                                itemsIndexed(
                                    rows,
                                    key = { index, row ->
                                        "$index:${row.text("shortLink","url","link")}"
                                    },
                                ) { i, row ->
                                    FeedRow(channel, row, i, cards = cards, sameDate = sameDate)
                                }
                            }
                        }
                    }
                }
            }
        }
        Column(
            Modifier.align(Alignment.BottomEnd).padding(end = 18.dp, bottom = footer + 10.dp),
            Arrangement.spacedBy(8.dp),
        ) {
            AnimatedVisibility(showTop) {
                Glass { Action(0xea46, "回到顶部") { scope.launch { list.animateScrollToItem(0) } } }
            }
            if (code == "featured") Glass { Action(0xed8c, "编辑总览") { hub.editor = true } }
            if (channel.rss && feed != null)
                Glass {
                    Action(if (cards) 0xecc0 else 0xec57, if (cards) "列表视图" else "卡片视图") {
                        list.requestScrollToItem(list.firstVisibleItemIndex)
                        cards = !cards
                        hub.account.save("cards.${channel.id}", cards.toString())
                    }
                }
        }
    }
}

@Composable
fun EmptyFeed() {
    Box(Modifier.fillMaxWidth().height(220.dp), Alignment.Center) { Label("暂无资讯", 16, secondary) }
}
