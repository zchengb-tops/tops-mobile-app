@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import android.text.Html
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.*
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.*

@Composable
fun Rank(i: Int) {
    val color =
        when (i) {
            0 -> up
            1 -> Color(0xffed9300)
            2 -> Color(0xffe5b000)
            else -> secondary
        }
    Label((i + 1).toString(), 15, color, Modifier.width(28.dp), FontWeight.Medium)
}

@Composable
fun Source(channel: Channel, small: Boolean = false) {
    val hub = LocalHub.current
    Row(
        Modifier.heightIn(min = 44.dp).clickable { hub.select(channel.id) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Logo(channel, if (small) 15 else 19)
        Spacer(Modifier.width(6.dp))
        Label(
            channel.title,
            if (small) 11 else 15,
            if (small) secondary else ink,
            weight = FontWeight.Medium,
            lines = 1,
        )
        if (!small) Ion(0xeb3c, 14, secondary)
    }
}

@Composable
fun FeedRow(
    channel: Channel,
    row: Json,
    i: Int,
    overview: Boolean = false,
    cards: Boolean = false,
    sameDate: Boolean = false,
) {
    val hub = LocalHub.current
    val code = channel.code
    val gap = if (compactMode) 6.dp else 11.dp
    val click = Modifier.fillMaxWidth().clickable(enabled = row.url != null) { hub.open(row.url) }
    val props = row.props
    val views = compact(props.text("viewers"))
    when (code) {
        "sina",
        "zhihu" ->
            Row(
                click
                    .heightIn(min = if (compactMode || overview) 44.dp else 48.dp)
                    .padding(vertical = if (code == "sina") 2.dp else gap),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Rank(i)
                Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
                    Label(row.title, lines = if (code == "sina") 1 else Int.MAX_VALUE)
                    if (code == "zhihu") Label(views, 13, secondary)
                }
                if (code == "sina") Label(views, 13, secondary, Modifier.padding(start = 10.dp))
                else if (row.art != null && row.art?.endsWith("/1.jpeg") != true)
                    Artwork(row.art, Modifier.padding(start = 12.dp).size(65.dp), 6)
            }
        "history" ->
            Row(click.height(IntrinsicSize.Min)) {
                Box(Modifier.width(10.dp).fillMaxHeight(), Alignment.TopCenter) {
                    Box(Modifier.width(1.dp).fillMaxHeight().background(faint))
                    Box(Modifier.padding(top = 14.dp).size(8.dp).background(orange, CircleShape))
                }
                Column(
                    Modifier.padding(start = 12.dp, top = 8.dp, bottom = 10.dp),
                    Arrangement.spacedBy(gap),
                ) {
                    Label(row.text("year") + "年", 14, secondary)
                    Label(row.title, 16, weight = FontWeight.Medium)
                    Label(row.summary, 14, secondary)
                }
            }
        "tiobe" ->
            Row(click.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                Label(
                    row.text("rankNum").ifEmpty { (i + 1).toString() },
                    13,
                    modifier = Modifier.width(36.dp),
                )
                Label(props.text("rankOfMonthLastYear"), 13, secondary, Modifier.width(42.dp))
                if (row.art != null) Artwork(row.art, Modifier.size(21.dp), 4)
                Label(row.title, 14, modifier = Modifier.weight(1f).padding(horizontal = 6.dp))
                Label(
                    props.text("ratings"),
                    13,
                    modifier = Modifier.width(62.dp),
                    align = TextAlign.End,
                )
                Label(
                    props.text("change"),
                    13,
                    if (props.optBoolean("isUp")) down else up,
                    Modifier.width(64.dp),
                    align = TextAlign.End,
                )
            }
        "rss" -> RssRow(channel, row, click, cards, sameDate)
        "xiaoyuzhou",
        "applePodcasts" -> PodcastRow(row, click)
        "doubanMovie" ->
            Row(click.padding(vertical = gap), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(19.dp).background(if (i < 3) orange else faint, CircleShape),
                    Alignment.Center,
                ) {
                    Label((i + 1).toString(), 11, if (i < 3) Color.White else secondary)
                }
                Artwork(
                    row.art,
                    Modifier.padding(horizontal = 10.dp)
                        .width(if (compactMode) 66.dp else 82.dp)
                        .aspectRatio(.71f),
                    6,
                )
                Column(Modifier.weight(1f), Arrangement.spacedBy(gap)) {
                    Label(row.title, 16, weight = FontWeight.Medium)
                    Label(
                        listOf("publishDate", "region", "type")
                            .map { row.text(it) }
                            .filter(String::isNotBlank)
                            .joinToString(" / "),
                        12,
                        secondary,
                    )
                    val rating = row.number("rate")
                    if (rating != null)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            val tint =
                                when {
                                    rating <= 4 -> Color(0xff99a9bf)
                                    rating < 8 -> Color(0xfff7ba2a)
                                    else -> Color(0xffff9900)
                                }
                            repeat(5) { index ->
                                val level = rating - index * 2
                                Ion(
                                    when {
                                        level >= 2 -> 0xee96
                                        level >= 1 -> 0xee97
                                        else -> 0xee9a
                                    },
                                    18,
                                    if (level < 1) secondary.copy(.4f) else tint,
                                )
                            }
                            Label("  " + rating.f(), 14, secondary)
                        }
                }
            }
        else -> ArticleRow(channel, row, click, overview)
    }
    if (code in listOf("zhihu", "sspai", "nnGroup", "tiobe")) HorizontalDivider(thickness = .5.dp)
}

@Composable
private fun ArticleRow(channel: Channel, row: Json, modifier: Modifier, overview: Boolean) {
    val code = channel.code
    val props = row.props
    val gap = if (compactMode) 6.dp else 12.dp
    val small = compactMode
    Row(modifier.padding(vertical = gap), verticalAlignment = Alignment.CenterVertically) {
        if (row.art != null || code != "nnGroup")
            Box {
                Artwork(
                    row.art,
                    Modifier.width(
                            if (small) 112.dp
                            else if (overview || code == "bilibili") 140.dp else 128.dp
                        )
                        .aspectRatio(
                            if (overview) 1.5f else if (code == "bilibili") 1.77f else 1.34f
                        ),
                )
                if (code == "nnGroup" && row.text("type").contains("video", true))
                    Ion(0xedc7, 20, Color.White)
            }
        Column(
            Modifier.weight(1f).padding(start = 12.dp),
            Arrangement.spacedBy(if (small) 5.dp else 8.dp),
        ) {
            if (overview) Source(channel, true)
            val title = row.title
            Text(
                buildAnnotatedString {
                    if (row.optBoolean("morningPaper") && title.startsWith("派早报")) {
                        withStyle(SpanStyle(color = up)) { append("派早报") }
                        append(title.drop(3))
                    } else append(title)
                },
                fontSize = (16 * LocalScale.current).sp,
                lineHeight = (22 * LocalScale.current).sp,
                maxLines = if (overview) 2 else 4,
                overflow = TextOverflow.Ellipsis,
            )
            when (code) {
                "sspai" ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Label(row.text("publishDate"), 12, secondary, Modifier.weight(1f))
                        Label("ϟ ${row.text("likeCount")}   ", 12, secondary)
                        Ion(0xeb16, 13, secondary)
                        Label(" " + row.text("commentCount"), 12, secondary)
                    }
                "bilibili" -> {
                    Label(props.text("owner"), 12, secondary, lines = 1)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Ion(0xedc7, 12, secondary)
                        Label(" " + compact(props.text("view")) + "   ", 12, secondary)
                        Ion(0xeed6, 13, secondary)
                        Label(" " + compact(props.text("like")), 12, secondary)
                    }
                }
                "36kr" -> {
                    Label(props.text("author"), 12, secondary)
                    val time = props.text("publishDate", "publishTime")
                    Label(dateLabel(time).ifBlank { time }, 12, secondary)
                }
                else -> {
                    Label(
                        listOf(row.text("publishDate"), row.text("consumingTime"))
                            .filter { it.isNotBlank() }
                            .joinToString("  |  "),
                        12,
                        secondary,
                    )
                    if (!overview) Label(row.summary, 13, secondary, lines = 4)
                }
            }
        }
    }
}

@Composable
private fun RssRow(
    channel: Channel,
    row: Json,
    modifier: Modifier,
    cards: Boolean,
    sameDate: Boolean,
) {
    val date = dateLabel(row.published, if (sameDate) "HH:mm" else "MM-dd")
    if (!cards) {
        Row(
            modifier.heightIn(min = 44.dp).padding(vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(5.dp).background(orange, CircleShape))
            Label(
                row.title,
                15,
                modifier = Modifier.weight(1f).padding(horizontal = 10.dp),
                lines = 1,
            )
            Label(date, 12, secondary)
        }
        return
    }
    val summary =
        remember(row) {
            val plain =
                row.text("description").replace("电#8195;", "电 ").replace(Regex("<[^>]+>"), " ")
            Html.fromHtml(plain, Html.FROM_HTML_MODE_LEGACY)
                .toString()
                .replace(Regex("\\s+"), " ")
                .trim()
        }
    val image =
        row.thumbnail(
            LocalHub.current.feeds[channel.key]?.text("originLink")?.web() ?: channel.feed
        )
    Column(
        Modifier.padding(vertical = 6.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(faint)
            .then(modifier)
            .padding(14.dp),
        Arrangement.spacedBy(8.dp),
    ) {
        if (image != null) Artwork(image, Modifier.fillMaxWidth().aspectRatio(2f))
        val topic =
            row.title
                .takeIf { it.startsWith("[") && it.substringAfter(']', "").isNotBlank() }
                ?.substringBefore(']')
                ?.drop(1)
                ?.trim()
        val headline =
            if (topic.isNullOrBlank()) row.title else row.title.substringAfter(']').trim()
        if (!topic.isNullOrBlank()) Label(topic, 12, orange)
        Label(headline, 16, weight = FontWeight.SemiBold)
        val prefix = summary.removeSuffix(headline).trim()
        val repeated =
            summary.endsWith(headline) &&
                prefix.length <= 24 &&
                (prefix.isEmpty() || prefix.endsWith("|") || prefix.endsWith("｜"))
        if (summary.isNotBlank() && !repeated) Label(summary, 14, secondary, lines = 4)
        Label(date, 12, secondary)
    }
}

@Composable
private fun PodcastRow(row: Json, modifier: Modifier) {
    val audio = LocalAudio.current
    val url = row.audio()?.takeUnless { LocalHub.current.editor }
    val context = LocalContext.current
    val minutes = row.number("duration")?.takeIf { it >= 0 }?.toLong()?.div(60)
    val release =
        timestamp(row.text("releaseDate"))?.atZone(java.time.ZoneId.systemDefault())?.toLocalDate()
    val time =
        if (release == null) ""
        else
            when (val days = ChronoUnit.DAYS.between(release, LocalDate.now())) {
                0L -> "今天"
                1L -> "昨天"
                in 2L..6L -> "${days}天前"
                else -> "${release.monthValue}月${release.dayOfMonth}日"
            }
    Row(
        modifier.padding(vertical = if (compactMode) 8.dp else 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Artwork(row.art, Modifier.size(if (compactMode) 64.dp else 82.dp), 8)
        Column(Modifier.weight(1f).padding(horizontal = 12.dp), Arrangement.spacedBy(4.dp)) {
            Label(row.title, 16, lines = 3)
            Label(row.text("author"), 12, secondary, lines = 1)
            val duration =
                when {
                    minutes == null -> "—"
                    minutes < 60L -> "${minutes}分钟"
                    else -> "${minutes/60}小时" + (if (minutes % 60 != 0L) "${minutes%60}分钟" else "")
                }
            Label("$duration   $time", 12, secondary)
        }
        if (url != null) {
            val current = audio.episode?.audio() == url
            val playing = current && audio.playing
            Box(Modifier.size(44.dp).background(faint, CircleShape), Alignment.Center) {
                if (current)
                    CircularProgressIndicator(
                        { audio.progress },
                        Modifier.fillMaxSize(),
                        orange,
                        strokeWidth = 2.dp,
                    )
                Action(if (playing) 0xed94 else 0xedc7, if (playing) "暂停" else "播放") {
                    audio.play(row)
                }
            }
        } else if (row.url != null && !LocalHub.current.editor)
            Action(0xed89, "在外部播放") { context.external(row.url.orEmpty()) }
    }
}

@Composable
fun TiobeHeader() {
    val now = LocalDate.now()
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
        Label("${now.year}", 12, secondary, Modifier.width(36.dp))
        Label("${now.year-1}", 12, secondary, Modifier.width(42.dp))
        Label("编程语言", 12, secondary, Modifier.weight(1f))
        Label("占比", 12, secondary, Modifier.width(62.dp), align = TextAlign.End)
        Label("变化", 12, secondary, Modifier.width(64.dp), align = TextAlign.End)
    }
}
