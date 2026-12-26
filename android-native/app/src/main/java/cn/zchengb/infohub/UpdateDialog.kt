package cn.zchengb.infohub

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

@Composable
fun UpdateDialog(info: Json) {
    val hub = LocalHub.current
    val context = LocalContext.current
    val version = info.text("latestVersion")
    val required = info.optBoolean("isMandatory")
    val url = info.text("updateUrl").web()?.takeIf { it.startsWith("https://") }
    val surface = if (dark) Color(0xff202020) else Color.White
    var failure by remember { mutableStateOf(false) }
    Dialog(
        onDismissRequest = { if (!required) hub.showUpdate = false },
        properties =
            DialogProperties(
                dismissOnBackPress = !required,
                dismissOnClickOutside = !required,
                usePlatformDefaultWidth = false,
            ),
    ) {
        BoxWithConstraints(Modifier.padding(24.dp).widthIn(max = 338.dp)) {
            val compact = maxHeight < 340.dp
            Surface(shape = RoundedCornerShape(32.dp), color = surface, shadowElevation = 10.dp) {
                Column(
                    Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    if (!compact) UpdateSunrise(surface)
                    Column(
                        Modifier.weight(1f, fill = false)
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = 18.dp)
                            .padding(top = if (compact) 22.dp else 4.dp),
                        Arrangement.spacedBy(10.dp),
                        Alignment.CenterHorizontally,
                    ) {
                        Label(
                            if (required) "请更新至 InfoHub v$version" else "🎉 InfoHub v$version 已发布",
                            21,
                            weight = FontWeight.Bold,
                            align = TextAlign.Center,
                        )
                        val notes =
                            if (required) "更新后即可继续使用 InfoHub。" else info.text("updateMessage")
                        if (notes.isNotEmpty())
                            Label(notes, 15, secondary, align = TextAlign.Center)
                        if (failure) Label("无法打开更新链接，请稍后重试", 13, up)
                    }
                    Row(
                        Modifier.padding(horizontal = 18.dp).padding(top = 23.dp, bottom = 18.dp),
                        Arrangement.spacedBy(10.dp),
                    ) {
                        if (!required) {
                            Button(
                                { hub.showUpdate = false },
                                Modifier.width(103.dp).heightIn(min = 48.dp),
                                colors =
                                    ButtonDefaults.buttonColors(
                                        containerColor = ink.copy(if (dark) .095f else .055f),
                                        contentColor = ink,
                                    ),
                            ) {
                                Text("稍后")
                            }
                        }
                        Button(
                            { failure = !context.external(url ?: "https://infohub.net.cn/") },
                            Modifier.weight(1f).heightIn(min = 48.dp),
                        ) {
                            Text("前往更新")
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun UpdateSunrise(surface: Color) {
    val night = dark
    val sky = if (night) Color(0xff1b2233) else Color(0xfffff9f1)
    val horizon = if (night) Color(0xff543733) else Color(0xfffcdbb8)
    Canvas(Modifier.fillMaxWidth().height(105.dp)) {
        val w = size.width
        val h = size.height
        val sun = Offset(.5f * w, .64f * h)
        drawRect(Brush.verticalGradient(listOf(sky, horizon)))
        drawCircle(
            Brush.radialGradient(listOf(orange.copy(.45f), Color.Transparent), sun, 122.dp.toPx()),
            123.dp.toPx(),
            sun,
        )
        drawCircle(orange.copy(if (night) .07f else .09f), 57.dp.toPx(), sun)
        drawCircle(orange.copy(if (night) .11f else .13f), 43.dp.toPx(), sun)
        drawCircle(
            Brush.verticalGradient(
                listOf(Color(0xffff991f), Color(0xffff5403)),
                .32f * h,
                .82f * h,
            ),
            31.dp.toPx(),
            sun,
        )
        fun ridge(y: Float, shade: Color, curves: Path.() -> Unit) {
            val path =
                Path().apply {
                    moveTo(0f, y * h)
                    curves()
                    lineTo(w, h)
                    lineTo(0f, h)
                    close()
                }
            drawPath(path, shade)
        }
        ridge(.52f, if (night) Color(0xff4d5769) else Color(0xffccd4db)) {
            cubicTo(.13f * w, .38f * h, .23f * w, .74f * h, .42f * w, .74f * h)
            cubicTo(.55f * w, .74f * h, .67f * w, .39f * h, .79f * w, .55f * h)
            cubicTo(.88f * w, .67f * h, .94f * w, .45f * h, w, .42f * h)
        }
        ridge(.77f, if (night) Color(0xff37404e) else Color(0xffe3e9ed)) {
            cubicTo(.16f * w, .71f * h, .21f * w, .44f * h, .36f * w, .62f * h)
            cubicTo(.48f * w, .75f * h, .59f * w, .86f * h, .74f * w, .71f * h)
            cubicTo(.84f * w, .60f * h, .91f * w, .67f * h, w, .54f * h)
        }
        ridge(.82f, surface) {
            cubicTo(.24f * w, 1.14f * h, .38f * w, .62f * h, .50f * w, .62f * h)
            cubicTo(.59f * w, .62f * h, .62f * w, .81f * h, .72f * w, .80f * h)
            cubicTo(.82f * w, .77f * h, .91f * w, .81f * h, w, .91f * h)
        }
        fun bird(x: Float, y: Float, span: Float) {
            val wings =
                Path().apply {
                    moveTo(x - span, y - .26f * span)
                    quadraticTo(x - .4f * span, y - .38f * span, x, y)
                    quadraticTo(x + .23f * span, y - .48f * span, x + .92f * span, y - .62f * span)
                }
            drawPath(
                wings,
                if (night) Color.White else Color.Black,
                alpha = .45f,
                style = Stroke(1.25.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round),
            )
        }
        bird(w * .227f, h * .30f, 6.dp.toPx())
        bird(w * .293f, h * .225f, 4.dp.toPx())
        bird(w * .77f, h * .35f, 4.5.dp.toPx())
    }
}
