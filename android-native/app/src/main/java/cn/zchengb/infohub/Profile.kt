@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import coil.compose.AsyncImage
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.*

@Composable
fun Profile() {
    val hub = LocalHub.current
    val account = hub.account
    val context = LocalContext.current
    var panel by rememberSaveable { mutableStateOf("") }
    var legal by rememberSaveable { mutableStateOf("") }
    val dismiss = { panel = "" }
    val profile = account.profile
    val footer = LocalFooter.current
    Column(
        Modifier.fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 22.dp)
            .padding(top = 25.dp, bottom = footer + 16.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Label("我的", 34, modifier = Modifier.weight(1f), weight = FontWeight.Bold)
            Asset("InfoHubLogo", Modifier.size(32.dp))
        }
        Row(
            Modifier.fillMaxWidth()
                .clickable { panel = if (account.loggedIn) "edit" else "login" }
                .padding(vertical = 27.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val avatar = profile?.text("avatar")?.web()
            if (avatar != null) Artwork(avatar, Modifier.size(44.dp), 22)
            else Box(Modifier.size(44.dp), Alignment.Center) { Ion(0xedab, 43, secondary) }
            Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
                Label(
                    if (account.loggedIn) profile?.text("name", "email").orEmpty().ifEmpty { "已登录" }
                    else "使用邮箱登录",
                    20,
                    weight = FontWeight.SemiBold,
                    lines = 1,
                )
                Label(
                    if (account.loggedIn) profile?.text("email").orEmpty() else "在不同设备间同步订阅",
                    13,
                    secondary,
                    lines = 1,
                )
            }
            Ion(0xeb3c, 16, secondary)
        }
        SettingMenu(
            "外观",
            "appearance",
            linkedMapOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色"),
            hub.appearance,
        ) {
            hub.appearance = it
            hub.save("appearance", it)
        }
        SettingMenu(
            "阅读字号",
            "reading",
            linkedMapOf("small" to "小", "standard" to "标准", "large" to "大"),
            hub.reading,
        ) {
            hub.reading = it
            hub.save("reading", it)
        }
        Setting(
            "订阅同步",
            "sync",
            if (!account.loggedIn) "未登录" else if (account.automatic) "自动同步" else "手动同步",
        ) {
            panel = if (account.loggedIn) "sync" else "prompt"
        }
        Setting("意见反馈", "feedback", arrow = 0xed89) {
            if (!context.external("https://jsj.top/f/T4STLU")) hub.message = "无法打开链接"
        }
        Setting("访问官网", "website", arrow = 0xed89) {
            if (!context.external("https://infohub.net.cn/")) hub.message = "无法打开链接"
        }
        Setting("服务协议", "terms") { legal = "terms" }
        Setting("隐私政策", "privacy") { legal = "privacy" }
        Setting(
            "版本",
            "version",
            (if (hub.update == null) "" else "新版本  ") + BuildConfig.VERSION_NAME,
            arrow = null,
        ) {
            if (hub.update != null) hub.showUpdate = true else hub.checkUpdate()
        }
    }
    when (panel) {
        "prompt" ->
            AlertDialog(
                onDismissRequest = dismiss,
                title = { Text("同步订阅") },
                text = { Text("登录后可同步订阅与总览") },
                confirmButton = { TextButton({ panel = "login" }) { Text("前往登录") } },
                dismissButton = { TextButton(dismiss) { Text("取消") } },
            )
        "login" -> Login(dismiss) { legal = it }
        "edit" -> if (account.loggedIn) EditProfile(dismiss) else LaunchedEffect(Unit) { dismiss() }
        "sync" -> if (account.loggedIn) Sync(dismiss) else LaunchedEffect(Unit) { dismiss() }
    }
    if (legal.isNotBlank()) {
        val paragraphs =
            remember(legal) {
                context.assets.open("$legal.txt").bufferedReader().use { it.readLines() }
            }
        Panel(paragraphs.first(), { legal = "" }) {
            LazyColumn(Modifier.fillMaxHeight(.86f)) {
                items(paragraphs.drop(1).filter(String::isNotBlank)) { text ->
                    val heading = text.first().isDigit() && text.length < 30
                    Label(
                        text,
                        if (heading) 19 else 16,
                        modifier = Modifier.padding(vertical = 9.dp),
                        weight = if (heading) FontWeight.Bold else FontWeight.Normal,
                    )
                }
            }
        }
    }
}

@Composable
private fun Setting(
    title: String,
    icon: String,
    subtitle: String = "",
    arrow: Int? = 0xeb3c,
    click: () -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).clickable(onClick = click),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(44.dp), Alignment.Center) {
            Asset("settings-$icon", Modifier.size(22.dp), ink.copy(.79f))
        }
        Label(
            title,
            15,
            modifier = Modifier.weight(1f).padding(start = 14.dp),
            weight = FontWeight.Medium,
        )
        Label(subtitle, 13, secondary, Modifier.padding(end = 9.dp))
        if (arrow != null) Ion(arrow, 16, secondary)
    }
}

@Composable
private fun SettingMenu(
    title: String,
    icon: String,
    options: Map<String, String>,
    value: String,
    change: (String) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Box(contentAlignment = Alignment.CenterEnd) {
        Setting(title, icon, options[value].orEmpty(), 0xeb33) { expanded = true }
        DropdownMenu(
            expanded,
            { expanded = false },
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
        ) {
            options.forEach { (key, text) ->
                DropdownMenuItem(
                    text = { Text(text) },
                    trailingIcon = { if (value == key) Ion(0xeb1e) },
                    onClick = {
                        change(key)
                        expanded = false
                    },
                )
            }
        }
    }
}

@Composable
private fun Login(close: () -> Unit, legal: (String) -> Unit) {
    val hub = LocalHub.current
    val scope = rememberCoroutineScope()
    var email by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var consent by remember { mutableStateOf(false) }
    var sent by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var remaining by remember { mutableIntStateOf(0) }
    var lastEmail by remember { mutableStateOf("") }
    var error by remember { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    LaunchedEffect(remaining) {
        if (remaining > 0) {
            delay(1000)
            remaining--
        }
    }
    fun submit(login: Boolean) {
        if (busy) return
        val address = email.trim()
        if (!android.util.Patterns.EMAIL_ADDRESS.matcher(address).matches()) {
            error = "请输入有效邮箱"
            return
        }
        if (!consent) {
            error = "请先阅读并同意服务协议和隐私政策"
            return
        }
        if (!login && lastEmail == address && remaining > 0) {
            sent = true
            return
        }
        scope.launch {
            busy = true
            error = ""
            try {
                if (login) {
                    hub.account.login(address, code)
                    hub.activateChannels()
                    close()
                } else {
                    hub.api.request("sign-in-verification-code/email", Json().put("email", address))
                    lastEmail = address
                    remaining = 60
                    sent = true
                    code = ""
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
    Panel("", close, canClose = !busy) {
        Box(Modifier.fillMaxWidth().fillMaxHeight(.80f)) {
            LoginHorizon(
                Modifier.align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .fillMaxHeight(.46f)
                    .heightIn(max = 380.dp)
            )
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(top = 22.dp),
                Arrangement.spacedBy(17.dp),
            ) {
                if (sent)
                    Action(0xeb2a, "返回邮箱") {
                        if (!busy) {
                            sent = false
                            code = ""
                            error = ""
                        }
                    }
                Label(if (sent) "输入验证码" else "使用邮箱登录", 26, weight = FontWeight.Bold)
                if (!sent) {
                    OutlinedTextField(
                        email,
                        { email = it },
                        Modifier.fillMaxWidth(),
                        enabled = !busy,
                        singleLine = true,
                        label = { Text("邮箱") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(consent, { consent = it })
                        Label("我已阅读并同意", 12, secondary)
                        Label("服务协议", 12, modifier = Modifier.clickable { legal("terms") })
                        Label("和", 12, secondary)
                        Label("隐私政策", 12, modifier = Modifier.clickable { legal("privacy") })
                    }
                } else {
                    Label("已发送至 $lastEmail", 14, secondary)
                    BasicTextField(
                        code,
                        { value ->
                            code = value.filter { it in '0'..'9' }.take(6)
                            error = ""
                        },
                        Modifier.fillMaxWidth().focusRequester(focus).semantics {
                            contentDescription = "验证码"
                        },
                        enabled = !busy,
                        singleLine = true,
                        keyboardOptions =
                            KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                        cursorBrush = SolidColor(Color.Transparent),
                        decorationBox = { field ->
                            Box {
                                Box(Modifier.size(1.dp).alpha(0f)) { field() }
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    repeat(6) { index ->
                                        Box(
                                            Modifier.weight(1f)
                                                .height(55.dp)
                                                .background(faint, RoundedCornerShape(11.dp))
                                                .border(
                                                    1.dp,
                                                    if (code.length == index) orange
                                                    else Color.Transparent,
                                                    RoundedCornerShape(11.dp),
                                                ),
                                            Alignment.Center,
                                        ) {
                                            Label(
                                                code.getOrNull(index)?.toString().orEmpty(),
                                                23,
                                                weight = FontWeight.SemiBold,
                                            )
                                        }
                                    }
                                }
                            }
                        },
                    )
                    LaunchedEffect(sent) { focus.requestFocus() }
                }
                if (error.isNotBlank()) Label(error, 13, up)
                Button(
                    { submit(sent) },
                    Modifier.fillMaxWidth().height(52.dp),
                    enabled = !busy && (!sent || code.length == 6),
                    shape = RoundedCornerShape(12.dp),
                ) {
                    Text(if (busy) "请稍候" else if (sent) "登录" else "发送验证码")
                }
                if (sent)
                    TextButton(
                        { submit(false) },
                        Modifier.fillMaxWidth(),
                        enabled = !busy && remaining == 0,
                    ) {
                        Text(if (remaining > 0) "$remaining 秒后重发" else "重新发送")
                    }
            }
        }
    }
}

@Composable
private fun LoginHorizon(modifier: Modifier) {
    val night = dark
    val sun = remember { Animatable(0f) }
    val back = remember { Animatable(0f) }
    val front = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        delay(220)
        launch { sun.animateTo(1f, spring(.60f, 91f)) }
        delay(40)
        launch { back.animateTo(1f, spring(.76f, 81f)) }
        delay(40)
        front.animateTo(1f, spring(.76f, 81f))
    }
    val navPadding = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    Canvas(modifier) {
        val margin = 18.dp.toPx()
        val w = size.width + 2 * margin
        val h = size.height
        translate(-margin) {
            val tint = Color(0xfff77000)
            val foreground = if (night) Color(0xff1c1c1e) else Color(0xfff2f2f7)
            drawRect(
                foreground,
                Offset(0f, h),
                Size(w, navPadding.toPx()),
                alpha = front.value.coerceIn(0f, 1f),
            )
            drawRect(
                Brush.verticalGradient(
                    listOf(Color.Transparent, tint.copy(if (night) .08f else .045f))
                ),
                size = Size(w, h),
            )
            val t = sun.value
            val width = w * .63f * (.92f + .08f * t)
            clipRect(0f, 0f, w, h) {
                drawOval(
                    tint.copy(if (night) .24f else .20f),
                    Offset(w * .72f - width / 2, 24.dp.toPx() + (1 - t) * 36.dp.toPx()),
                    Size(width, w * .63f * (.84f + .16f * t)),
                    alpha = t.coerceIn(0f, 1f),
                )
            }
            translate(top = (1 - back.value) * 18.dp.toPx()) {
                val path =
                    Path().apply {
                        moveTo(0f, h * .55f)
                        cubicTo(.20f * w, .53f * h, .40f * w, .17f * h, .53f * w, .42f * h)
                        cubicTo(.67f * w, .64f * h, .68f * w, .44f * h, .79f * w, .51f * h)
                        cubicTo(.89f * w, .55f * h, .94f * w, .61f * h, w, .64f * h)
                        lineTo(w, h + 1)
                        lineTo(0f, h + 1)
                        close()
                    }
                drawPath(
                    path,
                    if (night) Color(0xff2c2c2e) else Color(0xffe5e5ea),
                    alpha = back.value.coerceIn(0f, 1f),
                )
            }
            translate(top = (1 - front.value) * 26.dp.toPx()) {
                val path =
                    Path().apply {
                        moveTo(0f, h * .7f)
                        cubicTo(.17f * w, .69f * h, .24f * w, .54f * h, .38f * w, .70f * h)
                        cubicTo(.52f * w, .88f * h, .61f * w, .64f * h, .74f * w, .73f * h)
                        cubicTo(.83f * w, .76f * h, .92f * w, .85f * h, w, .90f * h)
                        lineTo(w, h + 1)
                        lineTo(0f, h + 1)
                        close()
                    }
                drawPath(path, foreground, alpha = front.value.coerceIn(0f, 1f))
            }
        }
    }
}

private suspend fun avatarPng(context: Context, uri: Uri) =
    withContext(Dispatchers.IO) {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, options)
        }
        require(options.outWidth > 0 && options.outHeight > 0)
        options.inJustDecodeBounds = false
        while (
            maxOf(options.outWidth, options.outHeight) / options.inSampleSize.coerceAtLeast(1) >
                1024
        ) options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
        val bitmap =
            context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, options)
            } ?: throw HubError("无法读取图片")
        val bytes = ByteArrayOutputStream()
        require(bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes))
        bytes.toByteArray()
    }

@Composable
private fun EditProfile(close: () -> Unit) {
    val hub = LocalHub.current
    val account = hub.account
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var name by
        remember(account.profile) { mutableStateOf(account.profile?.text("name").orEmpty()) }
    var avatar by remember { mutableStateOf<ByteArray?>(null) }
    var error by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
            if (uri != null)
                scope.launch {
                    busy = true
                    try {
                        avatar = avatarPng(context, uri)
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (_: Exception) {
                        error = "无法读取图片，请重试"
                    } finally {
                        busy = false
                    }
                }
        }
    Panel("个人资料", close, canClose = !busy) {
        Column(
            Modifier.fillMaxWidth().padding(bottom = 18.dp).verticalScroll(rememberScrollState()),
            Arrangement.spacedBy(15.dp),
        ) {
            Row(
                Modifier.fillMaxWidth().clickable(enabled = !busy) {
                    picker.launch(
                        PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                    )
                },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Label("头像", modifier = Modifier.weight(1f))
                AsyncImage(
                    avatar ?: account.profile?.text("avatar")?.web(),
                    "更换头像",
                    Modifier.size(56.dp).clip(CircleShape).background(faint),
                )
            }
            OutlinedTextField(
                name,
                { name = it },
                Modifier.fillMaxWidth(),
                enabled = !busy,
                label = { Text("名字") },
                singleLine = true,
            )
            if (error.isNotBlank()) Label(error, 13, up)
            if (account.profile == null)
                TextButton({ account.refreshProfile() }) { Text("重新加载用户资料") }
            Button(
                {
                    scope.launch {
                        busy = true
                        try {
                            account.editProfile(name, avatar)
                            close()
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (e: Exception) {
                            error = e.hint
                        } finally {
                            busy = false
                        }
                    }
                },
                Modifier.fillMaxWidth(),
                enabled = !busy && account.profile != null,
            ) {
                Text("保存")
            }
            TextButton(
                {
                    try {
                        account.logout()
                        close()
                    } catch (_: Exception) {
                        error = "退出失败，请重试"
                    }
                },
                Modifier.fillMaxWidth(),
                enabled = !busy,
            ) {
                Text("退出登录", color = up)
            }
        }
    }
}

@Composable
private fun Sync(close: () -> Unit) {
    val hub = LocalHub.current
    val account = hub.account
    var confirm by remember { mutableStateOf<Boolean?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    Panel("订阅同步", close, canClose = !busy) {
        Column(Modifier.padding(bottom = 20.dp), Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Label("自动同步", modifier = Modifier.weight(1f))
                Toggle(account.automatic, !busy) { account.changeAutomatic(it) }
            }
            Label("上次同步  ${account.lastSync}", 13, secondary)
            if (error.isNotEmpty()) Label(error, 13, up)
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            Button({ confirm = false }, Modifier.fillMaxWidth(), enabled = !busy) { Text("上传本机配置") }
            OutlinedButton({ confirm = true }, Modifier.fillMaxWidth(), enabled = !busy) {
                Text("恢复云端配置")
            }
        }
    }
    confirm?.let { download ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(if (download) "覆盖本机订阅？" else "覆盖云端订阅？") },
            confirmButton = {
                TextButton({
                    confirm = null
                    scope.launch {
                        error = ""
                        busy = true
                        try {
                            if (download) hub.restoreCloud()
                            else account.upload(encodeChannels(hub.channels))
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (e: Exception) {
                            error = e.hint
                        } finally {
                            busy = false
                        }
                    }
                }) {
                    Text("确定")
                }
            },
            dismissButton = { TextButton({ confirm = null }) { Text("取消") } },
        )
    }
}
