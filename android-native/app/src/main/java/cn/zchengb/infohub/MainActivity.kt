@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import android.content.Context
import android.content.Intent
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.viewmodel.compose.viewModel
import coil.Coil
import coil.ImageLoader
import coil.compose.AsyncImage
import coil.decode.SvgDecoder
import kotlinx.coroutines.*

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Coil.setImageLoader(
            ImageLoader.Builder(applicationContext).components { add(SvgDecoder.Factory()) }.build()
        )
        enableEdgeToEdge()
        setContent { InfoHub(viewModel()) }
    }
}

val LocalHub = staticCompositionLocalOf<Hub> { error("Missing InfoHub") }
val LocalFooter = compositionLocalOf { 76.dp }
val LocalScale = compositionLocalOf { 1f }
val ink
    @Composable get() = MaterialTheme.colorScheme.onBackground
val page
    @Composable get() = MaterialTheme.colorScheme.background
val faint
    @Composable get() = MaterialTheme.colorScheme.surfaceVariant
val secondary
    @Composable get() = MaterialTheme.colorScheme.onSurfaceVariant
val dark
    @Composable get() = page.luminance() < .5f
val selection
    @Composable get() = if (dark) Color(0xff545457) else Color(0xff404041)
val orange = Color(0xffef7000)
val up = Color(0xffd73c47)
val down = Color(0xff008b70)
val compactMode
    @Composable get() = LocalScale.current < 1f

fun Context.external(url: String): Boolean {
    val safe = url.web() ?: return false
    return runCatching {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(safe)))
            true
        }
        .getOrDefault(false)
}

@Composable
fun InfoHub(hub: Hub, start: Boolean = true) {
    val night =
        when (hub.appearance) {
            "dark" -> true
            "light" -> false
            else -> isSystemInDarkTheme()
        }
    val base = if (night) darkColorScheme() else lightColorScheme()
    val background = if (night) Color.Black else Color.White
    val text = if (night) Color.White else Color(0xff111112)
    val theme =
        base.copy(
            primary = text,
            onPrimary = background,
            background = background,
            onBackground = text,
            surface = background,
            onSurface = text,
            surfaceContainer = if (night) Color(0xff202023) else Color.White,
            surfaceVariant = if (night) Color(0xff242426) else Color(0xfff2f2f7),
            onSurfaceVariant = if (night) Color(0xffacacb1) else Color(0xff73737d),
            outlineVariant = text.copy(alpha = .09f),
        )
    val activity = androidx.activity.compose.LocalActivity.current as? ComponentActivity
    LaunchedEffect(night) {
        val style = if (night) SystemBarStyle.dark(0) else SystemBarStyle.light(0, 0x66000000)
        activity?.enableEdgeToEdge(style, style)
    }
    if (start) {
        LaunchedEffect(hub) { hub.start() }
        LifecycleResumeEffect(hub) {
            hub.onActive()
            onPauseOrDispose {}
        }
    }
    val density = Density(LocalDensity.current.density, 1f)
    val scale =
        when (hub.reading) {
            "small" -> .9f
            "large" -> 1.2f
            else -> 1f
        }
    MaterialTheme(colorScheme = theme) {
        CompositionLocalProvider(
            LocalHub provides hub,
            LocalDensity provides density,
            LocalScale provides scale,
        ) {
            Surface(Modifier.fillMaxSize()) {
                if (hub.loaded) MainContent(hub)
                else Asset("LaunchArtwork", Modifier.fillMaxSize().background(Color.White))
            }
        }
    }
}

@Composable
private fun MainContent(hub: Hub) {
    val density = LocalDensity.current
    val savedState = rememberSaveableStateHolder()
    var footer by remember { mutableStateOf(76.dp) }
    val player = rememberAudio()
    val account = hub.account
    CompositionLocalProvider(LocalAudio provides player, LocalFooter provides footer) {
        Box(Modifier.fillMaxSize().statusBarsPadding().displayCutoutPadding()) {
            key(account.owner) {
                AnimatedContent(
                    hub.tab,
                    transitionSpec = { fadeIn(tween(165)) togetherWith fadeOut(tween(110)) },
                    label = "Destination",
                ) { tab ->
                    savedState.SaveableStateProvider("${account.owner}:$tab") {
                        when (tab) {
                            0 -> Discover()
                            1 -> Subscriptions()
                            else -> Profile()
                        }
                    }
                }
            }
            Column(
                Modifier.align(Alignment.BottomCenter)
                    .widthIn(max = 552.dp)
                    .fillMaxWidth()
                    .onSizeChanged { footer = with(density) { it.height.toDp() } }
                    .padding(horizontal = 16.dp)
                    .padding(
                        top = 8.dp,
                        bottom =
                            maxOf(
                                8.dp,
                                WindowInsets.navigationBars
                                    .asPaddingValues()
                                    .calculateBottomPadding() - 8.dp,
                            ),
                    )
            ) {
                AnimatedVisibility(player.episode != null) {
                    Column {
                        MiniPlayer(player)
                        Spacer(Modifier.height(8.dp))
                    }
                }
                Navigation(hub)
            }
        }
        AnimatedVisibility(
            hub.article != null,
            enter = slideInHorizontally(spring(1f, 440f)) { it },
            exit = slideOutHorizontally(spring(1f, 440f)) { it },
        ) {
            val url = remember { hub.article }
            if (url != null) Reader(url) { hub.article = null }
        }
        if (hub.editor) OverviewEditor()
        if (hub.showPlayer && player.episode != null) PlayerSheet(player)
        if (hub.showUpdate) hub.update?.let { UpdateDialog(it) }
        val message = hub.message ?: account.notice
        if (message != null) {
            val close = {
                hub.message = null
                account.notice = null
            }
            AlertDialog(
                onDismissRequest = close,
                title = { Text("InfoHub") },
                text = { Text(message) },
                confirmButton = { TextButton(onClick = close) { Text("好") } },
            )
        }
    }
}

@Composable
fun Glass(
    modifier: Modifier = Modifier,
    radius: Dp = 40.dp,
    content: @Composable BoxScope.() -> Unit,
) {
    val shape = RoundedCornerShape(radius)
    Box(
        modifier
            .shadow(
                8.dp,
                shape,
                ambientColor = Color.Black.copy(.14f),
                spotColor = Color.Black.copy(.13f),
            )
            .clip(shape)
            .background(if (dark) Color(0xf0202022) else Color(0xf9fcfcfd))
            .border(.7.dp, ink.copy(.11f), shape),
        content = content,
    )
}

@Composable
private fun Navigation(hub: Hub) {
    val fraction by
        animateFloatAsState(hub.tab.toFloat(), spring(1f, 440f), label = "Bottom selection")
    Glass(Modifier.fillMaxWidth()) {
        BoxWithConstraints(Modifier.padding(4.dp).fillMaxWidth()) {
            val cell = (maxWidth - 8.dp) / 3
            val plate = minOf(108.dp, cell - 8.dp)
            Box(
                Modifier.offset {
                        IntOffset(
                            ((cell + 4.dp) * fraction + (cell - plate) / 2).roundToPx(),
                            3.dp.roundToPx(),
                        )
                    }
                    .size(plate, 38.dp)
                    .background(selection, CircleShape)
            )
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                listOf("发现", "订阅", "我的").forEachIndexed { i, name ->
                    val active = hub.tab == i
                    val color = if (active || dark) Color.White else secondary
                    Row(
                        Modifier.width(cell)
                            .height(44.dp)
                            .clip(CircleShape)
                            .clickable { hub.tab = i }
                            .semantics { selected = active },
                        Arrangement.Center,
                        Alignment.CenterVertically,
                    ) {
                        Ion(listOf(0xed6f, 0xed0f, 0xedab)[i], if (i == 1) 20 else 24, color)
                        Spacer(Modifier.width(8.dp))
                        Text(
                            name,
                            fontSize = 15.sp,
                            color = color,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun assetFont(name: String): FontFamily {
    val context = LocalContext.current
    return remember(name) { FontFamily(Typeface.createFromAsset(context.assets, "$name.ttf")) }
}

@Composable
fun Ion(code: Int, size: Int = 21, color: Color = ink) {
    Text(
        code.toChar().toString(),
        Modifier.clearAndSetSemantics {},
        fontSize = size.sp,
        lineHeight = size.sp,
        fontFamily = assetFont("Ionicons"),
        color = color,
    )
}

@Composable
fun Action(code: Int, label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    IconButton(onClick, modifier.size(44.dp).semantics { contentDescription = label }) { Ion(code) }
}

@Composable
fun Label(
    value: String,
    size: Int = 16,
    color: Color = ink,
    modifier: Modifier = Modifier,
    weight: FontWeight = FontWeight.Normal,
    lines: Int = Int.MAX_VALUE,
    align: TextAlign? = null,
) {
    val points = size * LocalScale.current
    Text(
        value,
        modifier,
        color,
        fontSize = points.sp,
        lineHeight = (points * 1.37f).sp,
        fontWeight = weight,
        maxLines = lines,
        overflow = TextOverflow.Ellipsis,
        textAlign = align,
        letterSpacing = 0.sp,
    )
}

@Composable
fun Asset(name: String, modifier: Modifier, tint: Color? = null) {
    val ext =
        if (name in setOf("channel-36kr", "channel-codexRadar", "InfoHubLogo", "LaunchArtwork"))
            "png"
        else "svg"
    AsyncImage(
        "file:///android_asset/$name.$ext",
        null,
        modifier,
        contentScale = ContentScale.Fit,
        colorFilter = tint?.let { ColorFilter.tint(it) },
    )
}

@Composable
fun Artwork(url: String?, modifier: Modifier, radius: Int = 10) {
    AsyncImage(
        url,
        null,
        modifier.clip(RoundedCornerShape(radius.dp)).background(faint),
        contentScale = ContentScale.Crop,
    )
}

@Composable
fun Logo(channel: Channel, size: Int = 20, active: Boolean = false) {
    val modifier = Modifier.size(size.dp)
    if (channel.rss) {
        Box(modifier) {
            Asset("RSSIcon", modifier)
            channel.raw.text("iconUrl").readerUrl()?.let {
                AsyncImage(it, null, modifier.clip(CircleShape))
            }
        }
    } else {
        val icon =
            when (channel.code) {
                "featured" -> "InfoHubLogo"
                "polymarket" ->
                    if (active || dark) "channel-polymarket-dark" else "channel-polymarket"
                else -> "channel-${channel.code}"
            }
        if (channel.supported)
            Asset(
                icon,
                modifier,
                if ((dark || active) && channel.code in setOf("arena", "applePodcasts")) Color.White
                else null,
            )
        else Ion(0xec51, size, secondary)
    }
}

@Composable
fun Options(
    items: List<String>,
    current: Int,
    modifier: Modifier = Modifier,
    onSelect: (Int) -> Unit,
) {
    BoxWithConstraints(modifier.height(32.dp).clip(CircleShape).background(faint).padding(2.dp)) {
        val width = maxWidth / items.size
        val x by animateDpAsState(width * current, spring(1f, 440f), label = "Segment")
        Box(
            Modifier.offset { IntOffset(x.roundToPx(), 0) }
                .width(width)
                .fillMaxHeight()
                .background(selection, CircleShape)
        )
        Row {
            items.forEachIndexed { i, item ->
                Box(
                    Modifier.width(width)
                        .fillMaxHeight()
                        .clickable { onSelect(i) }
                        .semantics { selected = i == current },
                    Alignment.Center,
                ) {
                    Text(
                        item,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (current == i) Color.White else ink,
                    )
                }
            }
        }
    }
}

@Composable
fun Panel(
    title: String,
    close: () -> Unit,
    canClose: Boolean = true,
    actions: @Composable RowScope.() -> Unit = {},
    content: @Composable () -> Unit,
) {
    ModalBottomSheet(
        onDismissRequest = { if (canClose) close() },
        sheetState =
            rememberModalBottomSheetState(
                skipPartiallyExpanded = true,
                confirmValueChange = { it != SheetValue.Hidden || canClose },
            ),
        containerColor = page,
        dragHandle = null,
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (canClose) Action(0xeb4b, "关闭", onClick = close) else Spacer(Modifier.width(44.dp))
            Label(title, 18, modifier = Modifier.weight(1f), weight = FontWeight.Bold)
            actions()
        }
        Box(
            Modifier.fillMaxWidth().imePadding().navigationBarsPadding().padding(horizontal = 18.dp)
        ) {
            content()
        }
    }
}
