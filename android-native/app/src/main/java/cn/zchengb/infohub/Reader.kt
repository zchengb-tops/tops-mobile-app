@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package cn.zchengb.infohub

import android.content.Intent
import android.webkit.*
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import kotlinx.coroutines.*

@Composable
fun Reader(url: String, close: () -> Unit) {
    val context = LocalContext.current
    val initialUrl = url.readerUrl()
    val upgrades = remember(url) { mutableSetOf<String>() }
    var current by remember { mutableStateOf(initialUrl ?: url) }
    var title by remember { mutableStateOf("") }
    var documentColor by remember { mutableStateOf<Color?>(null) }
    var progress by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    var canBack by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var web by remember { mutableStateOf<WebView?>(null) }
    BackHandler { if (web?.canGoBack() == true) web?.goBack() else close() }
    val surface = if (failed) page else documentColor ?: page
    val onLight = surface.luminance() > .179f
    val window = LocalActivity.current?.window
    DisposableEffect(window, onLight) {
        val bars = window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        val original = bars?.isAppearanceLightStatusBars
        bars?.isAppearanceLightStatusBars = onLight
        onDispose { if (original != null) bars.isAppearanceLightStatusBars = original }
    }
    Column(Modifier.fillMaxSize().background(surface).safeDrawingPadding()) {
        MaterialTheme(
            colorScheme =
                MaterialTheme.colorScheme.copy(
                    background = surface,
                    onBackground = if (onLight) Color.Black else Color.White,
                )
        ) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Action(0xeb2a, "返回", onClick = close)
                Label(
                    if (failed) "加载失败" else title,
                    16,
                    modifier = Modifier.weight(1f),
                    weight = FontWeight.SemiBold,
                    lines = 1,
                )
                Action(0xee73, "分享") {
                    context.startActivity(
                        Intent.createChooser(
                            Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_SUBJECT, title)
                                putExtra(Intent.EXTRA_TEXT, current)
                            },
                            "分享",
                        )
                    )
                }
                Box {
                    Action(0xebcf, "网页选项") { menu = true }
                    DropdownMenu(
                        menu,
                        { menu = false },
                        containerColor = MaterialTheme.colorScheme.surfaceContainer,
                    ) {
                        DropdownMenuItem(
                            text = { Text("网页后退") },
                            enabled = canBack,
                            onClick = {
                                menu = false
                                web?.goBack()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("刷新") },
                            onClick = {
                                menu = false
                                upgrades.clear()
                                web?.loadUrl(current)
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("在浏览器中打开") },
                            onClick = {
                                menu = false
                                context.external(current)
                            },
                        )
                    }
                }
            }
        }
        if (progress in 1..99)
            LinearProgressIndicator(
                { progress / 100f },
                Modifier.fillMaxWidth().height(2.dp),
                color = orange,
            )
        Box(Modifier.fillMaxSize()) {
            AndroidView(
                factory = { ctx ->
                    WebView(ctx).apply {
                        web = this
                        settings.apply {
                            javaScriptEnabled = true
                            domStorageEnabled = true
                            allowFileAccess = false
                            allowContentAccess = false
                            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                            setSupportZoom(true)
                            builtInZoomControls = true
                            displayZoomControls = false
                        }
                        CookieManager.getInstance().setAcceptThirdPartyCookies(this, false)
                        webChromeClient =
                            object : WebChromeClient() {
                                override fun onProgressChanged(view: WebView, percentage: Int) {
                                    progress = percentage
                                }

                                override fun onReceivedTitle(view: WebView, text: String?) {
                                    title = text.orEmpty()
                                }
                            }
                        webViewClient =
                            object : WebViewClient() {
                                private var loadId = 0

                                private fun upgrade(view: WebView, request: WebResourceRequest) {
                                    val url = request.url.toString().readerUrl()
                                    if (
                                        url != null &&
                                            request.method == "GET" &&
                                            upgrades.size < 6 &&
                                            upgrades.add(url)
                                    )
                                        view.loadUrl(url)
                                    else failed = true
                                }

                                override fun shouldOverrideUrlLoading(
                                    view: WebView,
                                    request: WebResourceRequest,
                                ): Boolean {
                                    val safe = request.url.toString().web() ?: return true
                                    if (!request.isForMainFrame || safe.startsWith("https://"))
                                        return false
                                    if (request.hasGesture()) upgrades.clear()
                                    upgrade(view, request)
                                    return true
                                }

                                override fun onPageStarted(
                                    view: WebView,
                                    address: String?,
                                    icon: android.graphics.Bitmap?,
                                ) {
                                    loadId++
                                    failed = false
                                    documentColor = null
                                    address?.readerUrl()?.let { current = it }
                                }

                                override fun onPageFinished(view: WebView, address: String?) {
                                    if (view.url != address || failed) return
                                    canBack = view.canGoBack()
                                    address?.readerUrl()?.let { current = it }
                                    val id = loadId
                                    // Read one computed color. No native interface is exposed to
                                    // webpages.
                                    view.evaluateJavascript(
                                        "getComputedStyle(document.body || document.documentElement).backgroundColor"
                                    ) { rgb ->
                                        if (id != loadId || failed || web !== view)
                                            return@evaluateJavascript
                                        val parts =
                                            rgb?.takeIf { it.length < 64 }
                                                ?.trim('"')
                                                ?.removePrefix("rgb(")
                                                ?.removeSuffix(")")
                                                ?.split(',')
                                                ?.map { it.trim().toIntOrNull() ?: -1 }
                                                .orEmpty()
                                        if (parts.size == 3 && parts.all { it in 0..255 }) {
                                            documentColor = Color(parts[0], parts[1], parts[2])
                                        }
                                    }
                                }

                                override fun onReceivedError(
                                    view: WebView,
                                    request: WebResourceRequest,
                                    error: WebResourceError,
                                ) {
                                    if (request.isForMainFrame) {
                                        if (request.url.scheme == "http") upgrade(view, request)
                                        else failed = true
                                    }
                                }
                            }
                        initialUrl?.let { loadUrl(it) }
                    }
                },
                modifier = Modifier.fillMaxSize(),
                onRelease = {
                    it.stopLoading()
                    it.destroy()
                    web = null
                },
            )
            if (failed)
                Box(Modifier.fillMaxSize().background(page), Alignment.Center) {
                    Failed {
                        upgrades.clear()
                        web?.loadUrl(current)
                    }
                }
        }
    }
}
