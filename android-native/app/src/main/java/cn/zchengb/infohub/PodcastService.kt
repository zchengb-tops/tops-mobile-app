@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.media3.common.*
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.*
import coil.compose.AsyncImage
import java.util.Locale
import kotlinx.coroutines.*
import kotlinx.coroutines.guava.await
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private fun Context.playback() = getSharedPreferences("podcast", Context.MODE_PRIVATE)

private fun positionKey(id: String) = "position." + accountKey(id)

private fun cover(row: Json): String? {
    val url = row.art ?: return null
    val host = url.toHttpUrlOrNull()?.host.orEmpty()
    return when {
        host in setOf("image.xyzcdn.net", "bts-image.xyzcdn.net") ->
            url.replace(Regex("@(thumbnail|small|middle)$"), "@large")
        host.endsWith(".mzstatic.com") && "/image/thumb/" in url ->
            url.replace("/240x240bb.", "/1200x1200bb.")
        else -> url
    }
}

class PodcastService : MediaSessionService() {
    private var session: MediaSession? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    @androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        val player =
            ExoPlayer.Builder(this)
                .setSeekBackIncrementMs(15000)
                .setSeekForwardIncrementMs(30000)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(C.USAGE_MEDIA)
                        .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
                        .build(),
                    true,
                )
                .setHandleAudioBecomingNoisy(true)
                .build()
        session = MediaSession.Builder(this, player).build()
        player.addListener(
            object : Player.Listener {
                override fun onIsPlayingChanged(isPlaying: Boolean) {
                    if (!isPlaying) saveProgress(player)
                }

                override fun onPlaybackStateChanged(playbackState: Int) {
                    if (playbackState == Player.STATE_ENDED) saveProgress(player)
                }
            }
        )
        scope.launch {
            while (isActive) {
                delay(3000)
                if (player.isPlaying) saveProgress(player)
            }
        }
    }

    private fun saveProgress(player: Player) {
        val id = player.currentMediaItem?.mediaId ?: return
        val value =
            if (player.playbackState == Player.STATE_ENDED) 0L
            else player.currentPosition.coerceAtLeast(0L)
        playback().edit().putLong(positionKey(id), value).apply()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onDestroy() {
        scope.cancel()
        session?.run {
            saveProgress(player)
            player.release()
            release()
        }
        session = null
        super.onDestroy()
    }
}

val LocalAudio = staticCompositionLocalOf<Audio> { error("Missing audio") }

class Audio(private val context: Context, private val hub: Hub) {
    private val prefs = context.playback()
    private var controller: MediaController? = null
    var episode by mutableStateOf<Json?>(null)
        private set

    var playing by mutableStateOf(false)
        private set

    var position by mutableLongStateOf(0L)
        private set

    var duration by mutableLongStateOf(0L)
        private set

    val progress
        get() = (position.toFloat() / duration.coerceAtLeast(1)).coerceIn(0f, 1f)

    suspend fun connect() {
        val token = SessionToken(context, ComponentName(context, PodcastService::class.java))
        val future = MediaController.Builder(context, token).buildAsync()
        try {
            val player = future.await()
            controller = player
            player.addListener(
                object : Player.Listener {
                    override fun onPlayerError(error: PlaybackException) {
                        hub.message = "播放失败，请检查音频来源或网络"
                    }

                    override fun onIsPlayingChanged(isPlaying: Boolean) {
                        playing = isPlaying
                    }
                }
            )
            val saved =
                prefs.getString("current", null)?.let { runCatching { Json(it) }.getOrNull() }
            if (saved != null && saved.audio() != null) {
                if (player.currentMediaItem == null) prepare(saved, player) else episode = saved
            }
            while (currentCoroutineContext().isActive) {
                playing = player.isPlaying
                position = player.currentPosition.coerceAtLeast(0L)
                if (player.duration > 0) duration = player.duration
                delay(500)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            hub.message = "播放器连接失败"
        } finally {
            controller = null
            MediaController.releaseFuture(future)
        }
    }

    private fun prepare(row: Json, player: MediaController) {
        val url = row.audio() ?: return
        val metadata =
            MediaMetadata.Builder()
                .setTitle(row.title)
                .setArtist(row.text("author"))
                .setArtworkUri(cover(row)?.let(Uri::parse))
                .build()
        val item =
            MediaItem.Builder().setMediaId(url).setUri(url).setMediaMetadata(metadata).build()
        duration = ((row.number("duration") ?: 0.0) * 1000).toLong()
        position =
            prefs.getLong(positionKey(url), 0L).takeUnless { duration > 0 && it >= duration - 1000 }
                ?: 0L
        player.setMediaItem(item, position)
        episode = row
        prefs.edit().putString("current", row.toString()).apply()
    }

    fun play(row: Json) {
        val player = controller ?: return
        if (episode?.audio() == row.audio()) {
            toggle()
            return
        }
        player.currentMediaItem?.let {
            prefs.edit().putLong(positionKey(it.mediaId), player.currentPosition).apply()
        }
        player.pause()
        prepare(row, player)
        player.prepare()
        player.play()
    }

    fun toggle() {
        val player = controller ?: return
        if (
            player.playWhenReady &&
                player.playbackState != Player.STATE_ENDED &&
                player.playerError == null
        )
            player.pause()
        else {
            if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
            if (player.playbackState == Player.STATE_IDLE) player.prepare()
            player.play()
        }
    }

    fun seek(ms: Long) {
        controller?.seekTo(ms.coerceIn(0L, duration.coerceAtLeast(0L)))
    }

    fun stop() {
        val player = controller ?: return
        player.currentMediaItem?.let {
            prefs.edit().putLong(positionKey(it.mediaId), player.currentPosition).apply()
        }
        player.stop()
        player.clearMediaItems()
        prefs.edit().remove("current").apply()
        episode = null
        hub.showPlayer = false
    }
}

@Composable
fun rememberAudio(): Audio {
    val context = LocalContext.current.applicationContext
    val hub = LocalHub.current
    val audio = remember(hub) { Audio(context, hub) }
    LaunchedEffect(audio) { audio.connect() }
    return audio
}

@Composable
fun MiniPlayer(audio: Audio) {
    val hub = LocalHub.current
    val row = audio.episode ?: return
    Glass(Modifier.fillMaxWidth(), 24.dp) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                Modifier.weight(1f).clickable { hub.showPlayer = true },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Artwork(row.art, Modifier.size(40.dp))
                Column(Modifier.weight(1f).padding(horizontal = 9.dp)) {
                    Label(row.title, 15, weight = FontWeight.SemiBold, lines = 1)
                    Label(row.text("author"), 12, secondary, lines = 1)
                }
            }
            Action(if (audio.playing) 0xed94 else 0xedc7, if (audio.playing) "暂停" else "播放") {
                audio.toggle()
            }
        }
    }
}

private fun clock(ms: Long) = String.format(Locale.US, "%d:%02d", ms / 60000, ms / 1000 % 60)

@Composable
fun PlayerSheet(audio: Audio) {
    val hub = LocalHub.current
    val row = audio.episode ?: return
    val context = LocalContext.current
    var seeking by remember { mutableStateOf<Float?>(null) }
    val collapse = { hub.showPlayer = false }
    ModalBottomSheet(
        onDismissRequest = collapse,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = page,
        dragHandle = null,
    ) {
        Box(Modifier.fillMaxWidth().fillMaxHeight(.94f).navigationBarsPadding()) {
            AsyncImage(
                cover(row),
                null,
                Modifier.fillMaxSize().blur(50.dp).alpha(.12f),
                contentScale = ContentScale.Crop,
            )
            Column(Modifier.fillMaxSize().padding(horizontal = 24.dp)) {
                Action(0xeb33, "收起", Modifier.align(Alignment.CenterHorizontally), collapse)
                Column(
                    Modifier.weight(1f).verticalScroll(rememberScrollState()),
                    Arrangement.spacedBy(16.dp),
                    Alignment.CenterHorizontally,
                ) {
                    Box(
                        Modifier.fillMaxWidth(.83f).aspectRatio(1f).clip(RoundedCornerShape(22.dp))
                    ) {
                        Artwork(row.art, Modifier.fillMaxSize())
                        AsyncImage(
                            cover(row),
                            null,
                            Modifier.fillMaxSize(),
                            contentScale = ContentScale.Crop,
                        )
                    }
                    Label(row.title, 21, weight = FontWeight.Bold, align = TextAlign.Center)
                    Label(row.text("author"), 15, secondary)
                    Column {
                        Slider(
                            seeking ?: audio.progress,
                            { seeking = it },
                            Modifier.semantics { contentDescription = "播放进度" },
                            onValueChangeFinished = {
                                seeking?.let { audio.seek((it * audio.duration).toLong()) }
                                seeking = null
                            },
                        )
                        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                            Label(clock(audio.position), 12, secondary)
                            Label(clock(audio.duration), 12, secondary)
                        }
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(25.dp),
                    ) {
                        TextButton({ audio.seek(audio.position - 15000) }) {
                            Text("↶ 15", fontSize = 20.sp)
                        }
                        IconButton(
                            { audio.toggle() },
                            Modifier.size(64.dp).semantics {
                                contentDescription = if (audio.playing) "暂停" else "播放"
                            },
                        ) {
                            Ion(if (audio.playing) 0xed94 else 0xedc7, 44)
                        }
                        TextButton({ audio.seek(audio.position + 30000) }) {
                            Text("30 ↷", fontSize = 20.sp)
                        }
                    }
                    TextButton({
                        val action =
                            if (android.os.Build.VERSION.SDK_INT >= 29)
                                android.provider.Settings.Panel.ACTION_VOLUME
                            else android.provider.Settings.ACTION_SOUND_SETTINGS
                        runCatching { context.startActivity(Intent(action)) }
                            .onFailure { hub.message = "无法打开系统声音设置" }
                    }) {
                        Text("音频输出")
                    }
                }
                TextButton(
                    { audio.stop() },
                    Modifier.align(Alignment.CenterHorizontally).heightIn(min = 48.dp),
                ) {
                    Text("结束播放", color = up)
                }
            }
        }
    }
}
