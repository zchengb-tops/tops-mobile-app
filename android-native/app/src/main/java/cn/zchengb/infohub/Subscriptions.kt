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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.zIndex
import kotlin.math.roundToInt
import kotlinx.coroutines.*
import org.json.JSONArray

@Composable
fun Toggle(checked: Boolean, enabled: Boolean = true, toggle: (Boolean) -> Unit) {
    Switch(
        checked,
        toggle,
        enabled = enabled,
        modifier = Modifier.scale(.82f),
        colors =
            SwitchDefaults.colors(checkedTrackColor = selection, checkedThumbColor = Color.White),
    )
}

@Composable
fun Subscriptions() {
    val hub = LocalHub.current
    val list = rememberLazyListState()
    var sorting by rememberSaveable { mutableStateOf(false) }
    var panel by remember { mutableStateOf("") }
    var edit by remember { mutableStateOf<Channel?>(null) }
    var remove by remember { mutableStateOf<Channel?>(null) }
    val visible = hub.channels.filterNot { it.code == "aiNews" }
    var draft by remember { mutableStateOf(visible) }
    val items = if (sorting) draft else visible
    val order = items.map { it.id }
    var previousFirst by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(panel) {
        if (panel.isEmpty() && previousFirst != null && order.firstOrNull() != previousFirst)
            list.animateScrollToItem(0)
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Box(Modifier.fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
            TextButton(
                {
                    if (sorting) {
                        val byId = hub.channels.associateBy { it.id }
                        val sorted =
                            order.mapNotNull { byId[it] } +
                                hub.channels.filterNot { it.id in order }
                        if (sorted != hub.channels) hub.editChannels(sorted)
                    } else draft = visible
                    sorting = !sorting
                },
                Modifier.align(Alignment.CenterStart),
            ) {
                Label(if (sorting) "完成" else "编辑", 15)
            }
            Label("资讯订阅", 17, weight = FontWeight.SemiBold)
            if (!sorting)
                Row(Modifier.align(Alignment.CenterEnd)) {
                    Action(0xee8e, "精选 RSS") {
                        previousFirst = order.firstOrNull()
                        panel = "recommend"
                    }
                    Action(0xea04, "添加 RSS 频道") {
                        previousFirst = order.firstOrNull()
                        edit = null
                        panel = "rss"
                    }
                }
        }
        LazyColumn(
            state = list,
            contentPadding = PaddingValues(bottom = LocalFooter.current + 16.dp),
        ) {
            items(items, key = { it.id }) { channel ->
                var offset by remember { mutableFloatStateOf(0f) }
                val min = if (LocalScale.current > 1f) 68.dp else 60.dp
                val modifier =
                    Modifier.zIndex(if (offset != 0f) 1f else 0f).offset {
                        IntOffset(0, offset.roundToInt())
                    }
                val content: @Composable () -> Unit = {
                    Row(
                        Modifier.fillMaxWidth()
                            .heightIn(min = min)
                            .background(page)
                            .clickable(enabled = channel.rss && !sorting) {
                                edit = channel
                                panel = "rss"
                            }
                            .padding(vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Logo(channel, 25)
                        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Label(
                                    channel.name,
                                    16,
                                    modifier = Modifier.weight(1f, fill = false),
                                    weight = FontWeight.Medium,
                                    lines = 1,
                                )
                                if (channel.rss)
                                    Asset("RSSIcon", Modifier.padding(start = 6.dp).size(14.dp))
                            }
                            Label(
                                if (channel.supported) channel.detail.ifEmpty { channel.title }
                                else "此频道暂未开放 Mobile 版本",
                                12,
                                secondary,
                                lines = 1,
                            )
                        }
                        if (sorting) {
                            if (channel.rss)
                                Action(0xeef7, "删除 ${channel.title}") { remove = channel }
                            SortHandle(
                                list,
                                channel.id,
                                order,
                                { from, to -> draft = draft.move(from, to) },
                            ) {
                                offset = it
                            }
                        } else {
                            if (channel.code == "featured" && channel.enabled)
                                Action(0xed8c, "编辑总览") { hub.editor = true }
                            Box(Modifier.semantics { contentDescription = "订阅 ${channel.title}" }) {
                                Toggle(channel.enabled, channel.supported) { hub.toggle(channel) }
                            }
                        }
                    }
                    HorizontalDivider(thickness = .5.dp)
                }
                if (channel.rss && !sorting) {
                    val state =
                        rememberSwipeToDismissBoxState(
                            confirmValueChange = { destination ->
                                when (destination) {
                                    SwipeToDismissBoxValue.StartToEnd -> {
                                        edit = channel
                                        panel = "rss"
                                    }
                                    SwipeToDismissBoxValue.EndToStart -> remove = channel
                                    else -> Unit
                                }
                                false
                            }
                        )
                    SwipeToDismissBox(
                        state,
                        backgroundContent = {
                            val deleting =
                                state.dismissDirection == SwipeToDismissBoxValue.EndToStart
                            Box(
                                Modifier.fillMaxSize()
                                    .background(if (deleting) up else Color(0xff3868ce))
                                    .padding(horizontal = 16.dp),
                                if (deleting) Alignment.CenterEnd else Alignment.CenterStart,
                            ) {
                                Label(if (deleting) "删除" else "编辑", 15, Color.White)
                            }
                        },
                    ) {
                        Column { content() }
                    }
                } else Column(modifier) { content() }
            }
        }
    }
    when (panel) {
        "recommend" -> Recommendations { panel = "" }
        "rss" -> RssEditor(edit) { panel = "" }
    }
    remove?.let { channel ->
        AlertDialog(
            onDismissRequest = { remove = null },
            title = { Text("删除「${channel.title}」？") },
            confirmButton = {
                TextButton({
                    hub.editChannels(hub.channels.filterNot { it.id == channel.id })
                    draft = draft.filterNot { it.id == channel.id }
                    remove = null
                }) {
                    Text("删除", color = up)
                }
            },
            dismissButton = { TextButton({ remove = null }) { Text("取消") } },
        )
    }
}

@Composable
private fun RssEditor(edit: Channel?, close: () -> Unit) {
    val hub = LocalHub.current
    var address by rememberSaveable { mutableStateOf(edit?.feed.orEmpty()) }
    var name by rememberSaveable { mutableStateOf(edit?.title.orEmpty()) }
    var error by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    fun run(save: Boolean) {
        if (busy) return
        scope.launch {
            busy = true
            error = ""
            try {
                val link = address.trim().web() ?: throw HubError("请输入有效的 RSS 链接")
                if (save) {
                    hub.saveRss(name, link, edit)
                    close()
                } else {
                    val result =
                        hub.api.request("rss-resource/title", query = mapOf("rssUrl" to link))
                    name =
                        ((result as? String) ?: (result as? Json)?.title).orEmpty().ifBlank {
                            throw HubError("无法解析，请手动填写名称")
                        }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (e: Exception) {
                error = e.hint
            } finally {
                busy = false
            }
        }
    }
    Panel(
        if (edit == null) "添加 RSS 频道" else "编辑 RSS 频道",
        close,
        canClose = !busy,
        actions = {
            IconButton(
                { run(true) },
                enabled = !busy && name.isNotBlank() && address.isNotBlank(),
                modifier = Modifier.semantics { contentDescription = "保存" },
            ) {
                Ion(0xeb1e)
            }
        },
    ) {
        Column(
            Modifier.padding(vertical = 20.dp).verticalScroll(rememberScrollState()),
            Arrangement.spacedBy(15.dp),
        ) {
            OutlinedTextField(
                address,
                { address = it },
                Modifier.fillMaxWidth(),
                enabled = !busy,
                label = { Text("RSS 链接") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
            )
            OutlinedTextField(
                name,
                { name = it },
                Modifier.fillMaxWidth(),
                enabled = !busy,
                label = { Text("资讯名称") },
                singleLine = true,
                trailingIcon = { Action(0xee8e, "尝试解析名称") { run(false) } },
            )
            if (error.isNotEmpty()) Label(error, 13, up)
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            Label("搜索「网站名 + RSS」，或使用 RSSHub 查找订阅链接", 13, secondary)
        }
    }
}

@Composable
private fun Recommendations(close: () -> Unit) {
    val hub = LocalHub.current
    val scope = rememberCoroutineScope()
    var results by remember { mutableStateOf<List<Json>?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf<Json?>(null) }
    val errors = remember { mutableStateMapOf<String, String>() }
    LaunchedEffect(retry) {
        failed = false
        try {
            results =
                (hub.api.request("rss-recommendations") as JSONArray).objects().filter {
                    it.text("rssUrl").web() != null && it.title.isNotEmpty()
                }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            failed = true
        }
    }
    Panel("精选 RSS", close) {
        LazyColumn(Modifier.fillMaxHeight(.72f)) {
            when {
                failed -> item { Failed { retry++ } }
                results == null -> item { Busy() }
                results.isNullOrEmpty() -> item { Label("暂无推荐", 14, secondary) }
            }
            items(results.orEmpty()) { item ->
                val url = item.text("rssUrl")
                val subscribed =
                    hub.channels.any { it.rss && it.enabled && it.feed.web() == url.web() }
                Row(
                    Modifier.padding(vertical = 11.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val icon = item.text("iconUrl").web()
                    if (icon != null) Artwork(icon, Modifier.size(30.dp), 8)
                    else Asset("RSSIcon", Modifier.size(28.dp))
                    Column(Modifier.weight(1f).padding(horizontal = 10.dp)) {
                        Label(item.title, 16, weight = FontWeight.Medium)
                        Label(item.text("description"), 12, secondary, lines = 2)
                        errors[url]?.let { Label(it, 12, up) }
                    }
                    TextButton(
                        {
                            scope.launch {
                                saving = item
                                errors.remove(url)
                                try {
                                    hub.saveRss(item.title, url, recommendation = item)
                                } catch (cancelled: CancellationException) {
                                    throw cancelled
                                } catch (e: Exception) {
                                    errors[url] = e.hint
                                } finally {
                                    saving = null
                                }
                            }
                        },
                        enabled = !subscribed && saving == null,
                    ) {
                        Text(if (subscribed) "已订阅" else if (saving == item) "订阅中" else "订阅")
                    }
                }
                HorizontalDivider()
            }
        }
    }
}
