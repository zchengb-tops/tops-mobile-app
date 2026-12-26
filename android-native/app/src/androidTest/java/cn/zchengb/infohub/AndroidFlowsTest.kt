package cn.zchengb.infohub

import android.app.Application
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AndroidFlowsTest {
    @get:Rule val compose = createComposeRule()
    private val app
        get() = ApplicationProvider.getApplicationContext<Application>()

    private lateinit var hub: Hub
    private val calls = CopyOnWriteArrayList<String>()
    @Volatile private var identity = "a@example.invalid"
    @Volatile private var expired = false
    private val releaseResponse = CountDownLatch(1)
    @Volatile private var marketResponse: (String) -> String = { "{}" }
    private val intraday =
        """{"date":"2026-12-12","timeZone":"Asia/Shanghai","series":{
        "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-12T09:30":45,"2026-12-12T11:00":46}},
        "silverUsdOz":{"symbol":"XAG","prices":{"2026-12-12T11:00":2}},
        "goldCnyGram":{"symbol":"Au(T+D)","prices":{"2026-12-12T10:00":34}},
        "silverCnyGram":{"symbol":"Ag(T+D)","prices":{"2026-12-12T10:00":3}}}}"""
    private val monthly = """{"goldUsdOz":{"prices":{"2026-12-10":2900,"2026-12-11":2930}}}"""

    private fun events(vararg ids: Int, next: String? = null): String {
        val rows =
            ids.joinToString(",") { id ->
                """{"title":"预测测试 $id","slug":"test-$id","volume24hUsd":1500,
                "outcomes":[{"label":"Yes","probability":0.25},{"label":"No","probability":0.75}]}"""
            }
        return """{"events":[$rows]}""".let { Json(it).put("nextCursor", next).toString() }
    }

    @Before
    fun prepare() {
        val client =
            OkHttpClient.Builder().addInterceptor { chain ->
                val request = chain.request()
                val path = request.url.encodedPath.removePrefix("/api/")
                calls.add(request.method + " " + path)
                val payload =
                    when (path) {
                        "news/precious-metals",
                        "news/precious-metals/intraday",
                        "/polymarket/api/events",
                        "/polymarket/api/events/tech",
                        "/polymarket/api/events/all/abc" -> marketResponse(path)
                        "app/versions" ->
                            """{"versions":{"ios":{"latestVersion":"5.0","isMandatory":true},
                    "android":{"latestVersion":"2.0","updateMessage":"新增频道","isMandatory":false}}}"""
                        "user/sign-in" -> Json().put("accessToken", "fixture-$identity").toString()
                        "user/me" -> Json().put("email", identity).put("name", "Reader").toString()
                        "user/news-channel-config" ->
                            if (request.method == "POST") {
                                """{"newVersion":"1"}"""
                            } else {
                                val channels =
                                    defaultChannels().map {
                                        if (it.id == "stock") it.toggle(false) else it
                                    }
                                Json()
                                    .put("version", "2")
                                    .put("content", encodeChannels(channels))
                                    .toString()
                            }
                        "user/news-channel-config/version" -> """{"version":"different"}"""
                        "rss-resource/title" -> "\"测试订阅\""
                        "rss-resource" -> """{"description":"测试内容"}"""
                        "rss-news" ->
                            """[{"rssUrl":"https://example.invalid/feed","items":[{"title":"来自测试源"}]}]"""
                        else -> "{}"
                    }
                Response.Builder()
                    .request(request)
                    .protocol(Protocol.HTTP_1_1)
                    .code(if (expired) 401 else 200)
                    .message("fixture")
                    .body(payload.toResponseBody("application/json".toMediaType()))
                    .build()
            }
        val storage = "infohub-instrumentation"
        app.getSharedPreferences(storage, 0).edit().clear().commit()
        app.getSharedPreferences("$storage.session", 0).edit().clear().commit()
        hub = Hub(app, Api("https://fixture.invalid/api/", client), storage)
        hub.account.save("channels", encodeChannels(defaultChannels()))
        hub.activateChannels()
        hub.loaded = true
        hub.feeds["sina"] = Json("""{"items":[{"title":"测试热搜"}]}""")
        hub.failures["zhihu"] = true
    }

    @After
    fun release() {
        releaseResponse.countDown()
        hub.scope.cancel()
    }

    @Test
    fun swipeThenSelectPreviousChannel() {
        compose.setContent { InfoHub(hub, start = false) }
        compose.onNodeWithText("测试热搜").assertIsDisplayed()
        compose.onNodeWithTag("channels").performTouchInput { swipeLeft() }
        compose.waitUntil(5000) { hub.selected == "zhihu" }
        compose.onNodeWithText("Oops, 加载失败").assertIsDisplayed()
        compose.onNodeWithText("微博").performClick()
        compose.onNodeWithText("测试热搜").assertIsDisplayed()
        compose.runOnIdle { assertEquals("sina", hub.selected) }
    }

    @Test
    fun signedOutSyncRequiresLoginAndConsent() {
        compose.setContent { InfoHub(hub, start = false) }
        compose.onNodeWithText("我的").performClick()
        compose.onNodeWithText("订阅同步").performClick()
        compose.onNodeWithText("前往登录").performClick()
        compose.onNode(hasSetTextAction()).performTextInput(identity)
        compose.onNodeWithText("发送验证码").performClick()
        compose.onNodeWithText("请先阅读并同意服务协议和隐私政策").assertExists()
        assertTrue(calls.isEmpty())
    }

    @Test
    fun updateUsesOnlyAndroidAndHonorsMandatoryFlag() {
        compose.setContent { InfoHub(hub, start = false) }
        compose.onNodeWithText("我的").performClick()
        compose.onNodeWithText("版本").performClick()
        compose.waitUntil(5000) { hub.showUpdate }
        compose.onNodeWithText("🎉 InfoHub v2.0 已发布").assertIsDisplayed()
        compose.onNodeWithText("新增频道").assertIsDisplayed()
        compose.onNodeWithText("稍后").performClick()
        compose.runOnIdle {
            assertFalse(hub.showUpdate)
            hub.update = hub.update!!.copyJson().put("isMandatory", true)
            hub.showUpdate = true
        }
        compose.onNodeWithText("请更新至 InfoHub v2.0").assertIsDisplayed()
        compose.onNodeWithText("稍后").assertDoesNotExist()
        compose.onNodeWithText("前往更新").assertIsDisplayed()
    }

    @Test
    fun overviewHasPreviewAndEditing() {
        compose.setContent { InfoHub(hub, start = false) }
        compose.onNodeWithText("订阅").performClick()
        compose.onNodeWithContentDescription("编辑总览").performClick()
        compose.onNodeWithContentDescription("预览").performClick()
        compose.onNodeWithText("总览预览").assertIsDisplayed()
        compose.onNodeWithContentDescription("继续编辑").performClick()
        compose.onNodeWithText("个性化总览").assertIsDisplayed()
    }

    @Test
    fun overviewShowsBothMarketsAndHonorsHiddenSources() {
        marketResponse = { path ->
            if (path.endsWith("intraday")) intraday else events(1, 2, 2, 3, 4)
        }
        hub.selected = "featured"
        hub.feeds.clear()
        hub.failures.clear()
        hub.predictions.select("tech")
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { hub.metals["1D"] != null && hub.overviewEvents != null }
        for (label in listOf("国际黄金", "国际白银", "国内黄金", "国内白银", "$46.00", "¥3.000", "预测测试 3")) {
            compose.onNodeWithText(label).assertIsDisplayed()
        }
        compose.onNodeWithText("预测测试 4").assertDoesNotExist()
        compose.onAllNodesWithText("75%").assertCountEquals(3)
        compose.onAllNodesWithText("24h $1.50K").assertCountEquals(3)
        assertEquals("tech", hub.predictions.category)
        assertEquals(1, calls.count { it == "GET /polymarket/api/events" })
        compose.runOnIdle {
            hub.account.saveOverview(Overview(hiddenChannels = setOf("polymarket")))
        }
        compose.onNodeWithText("预测测试 1").assertDoesNotExist()
        compose.onNodeWithText("国内黄金").assertIsDisplayed()
        compose.runOnIdle { hub.loadOverview(hub.currentOverview(), true) }
        compose.waitUntil(5000) { calls.count { it.endsWith("/intraday") } == 2 }
        assertEquals(1, calls.count { it == "GET /polymarket/api/events" })
    }

    @Test
    fun overviewKeepsItsPlaceAndRetriesOnlyTheFailedMarket() {
        hub.selected = "featured"
        hub.feeds.clear()
        hub.failures.clear()
        marketResponse = { path ->
            if (path.endsWith("intraday")) intraday
            else {
                releaseResponse.await(10, TimeUnit.SECONDS)
                "{}"
            }
        }
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { hub.metals["1D"] != null && hub.loadingOverviewEvents }
        compose.onNodeWithText("国际黄金").assertIsDisplayed()
        compose
            .onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate))
            .assertIsDisplayed()
        compose.onNodeWithText("暂无资讯").assertDoesNotExist()
        releaseResponse.countDown()
        compose.waitUntil(5000) { hub.failures["overviewMarkets"] == true }
        marketResponse = { events() }
        compose.onNodeWithText("加载失败，点击重试").performClick()
        compose.waitUntil(5000) { hub.overviewEvents != null }
        compose.onNodeWithText("暂无开放的预测事件").assertIsDisplayed()
        compose.onNodeWithText("国际黄金").assertIsDisplayed()
        assertEquals(1, calls.count { it.endsWith("/intraday") })
        assertEquals(2, calls.count { it.endsWith("/events") })
        assertEquals(3, calls.size)
    }

    @Test
    fun initialMarketLoadersMatchOtherTabsAndEmptySuccessStaysEmpty() {
        marketResponse = { path ->
            releaseResponse.await(10, TimeUnit.SECONDS)
            if (path == "news/precious-metals") monthly else events()
        }
        hub.feeds.clear()
        compose.setContent { InfoHub(hub, start = false) }
        val indicator = compose.onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate))
        val baseline = indicator.assertIsDisplayed().fetchSemanticsNode().boundsInRoot.center
        compose.runOnIdle { hub.select("preciousMetals") }
        compose.waitUntil(5000) { "GET news/precious-metals" in calls }
        assertEquals(
            baseline,
            indicator.assertIsDisplayed().fetchSemanticsNode().boundsInRoot.center,
        )
        compose.onNodeWithText("1M").assertDoesNotExist()
        compose.runOnIdle { hub.select("polymarket") }
        compose.waitUntil(5000) { "GET /polymarket/api/events" in calls }
        assertEquals(
            baseline,
            indicator.assertIsDisplayed().fetchSemanticsNode().boundsInRoot.center,
        )
        compose.onNodeWithText("暂无资讯").assertDoesNotExist()
        releaseResponse.countDown()
        compose.waitUntil(5000) { hub.predictions.events != null && hub.metals["1M"] != null }
        compose.onNodeWithText("暂无资讯").assertIsDisplayed()
        compose.runOnIdle { hub.select("preciousMetals") }
        compose.onNodeWithText("1M").assertIsDisplayed()
        compose.runOnIdle { hub.select("polymarket") }
        compose.onNodeWithText("暂无资讯").assertIsDisplayed()
        assertEquals(1, calls.count { it == "GET /polymarket/api/events" })
    }

    @Test
    fun refreshingPredictionsKeepsRowsAndRetriesTheFirstPage() {
        hub.selected = "polymarket"
        marketResponse = { events(1) }
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { hub.predictions.events != null }
        marketResponse = {
            releaseResponse.await(10, TimeUnit.SECONDS)
            "{}"
        }
        compose.onNodeWithTag("channels").performTouchInput { swipeDown() }
        compose.waitUntil(5000) { hub.predictions.loading == Predictions.Page.FIRST }
        compose.onNodeWithText("预测测试 1").assertIsDisplayed()
        compose
            .onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate))
            .assertIsDisplayed()
        releaseResponse.countDown()
        compose.waitUntil(5000) { hub.predictions.failed == Predictions.Page.FIRST }
        compose.onNodeWithText("预测测试 1").assertIsDisplayed()
        marketResponse = { events(2) }
        compose.onNodeWithText("重新加载").performClick()
        compose.waitUntil(5000) { hub.predictions.events?.firstOrNull()?.text("slug") == "test-2" }
        compose.onNodeWithText("预测测试 2").assertIsDisplayed()
        compose.onNodeWithText("预测测试 1").assertDoesNotExist()
        assertEquals(3, calls.count { it == "GET /polymarket/api/events" })
    }

    @Test
    fun marketFailuresUseSharedRetryAndKeepPreviousResultsOnRefresh() {
        hub.selected = "preciousMetals"
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { hub.failures["metals:1M"] == true }
        compose.onNodeWithText("Oops, 加载失败").assertIsDisplayed()
        marketResponse = { monthly }
        compose.onNodeWithText("点击重试").performClick()
        compose.waitUntil(5000) { hub.metals["1M"] != null }
        compose.onNodeWithText("金银比", substring = true).assertIsDisplayed()
        marketResponse = { "{}" }
        compose.onNodeWithTag("channels").performTouchInput { swipeDown() }
        compose.waitUntil(5000) { hub.failures["metals:1M"] == true }
        compose.onNodeWithText("重新加载").assertIsDisplayed()
        compose.onNodeWithText("金银比", substring = true).assertIsDisplayed()
        compose.runOnIdle { hub.select("polymarket") }
        compose.waitUntil(5000) { hub.predictions.failed == Predictions.Page.FIRST }
        compose.onNodeWithText("Oops, 加载失败").assertIsDisplayed()
        marketResponse = { events(1, next = "abc") }
        compose.onNodeWithText("点击重试").performClick()
        compose.waitUntil(5000) { hub.predictions.failed == Predictions.Page.MORE }
        compose.onNodeWithText("预测测试 1").assertIsDisplayed()
        marketResponse = { events(1, 2) }
        compose.onNodeWithText("重新加载").performClick()
        compose.waitUntil(5000) { hub.predictions.events?.size == 2 }
        compose.onNodeWithText("预测测试 2").assertIsDisplayed()
        assertEquals(2, calls.count { it.endsWith("/all/abc") })
    }

    @Test
    fun controlsStayUsableWhileAFilterLoads() {
        marketResponse = { path ->
            when (path) {
                "news/precious-metals" -> monthly
                "/polymarket/api/events" -> events(1)
                else -> {
                    releaseResponse.await(12, TimeUnit.SECONDS)
                    if (path.endsWith("intraday")) intraday else events()
                }
            }
        }
        hub.selected = "preciousMetals"
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { hub.metals["1M"] != null }
        compose.onNodeWithText("1D").performClick()
        compose.waitUntil(5000) { calls.any { it.endsWith("/intraday") } }
        compose.onNodeWithText("6M").assertIsDisplayed().performClick()
        compose.onNodeWithText("金银比", substring = true).assertIsDisplayed()
        compose.runOnIdle { hub.select("polymarket") }
        compose.waitUntil(5000) { hub.predictions.events != null }
        compose.onNodeWithText("科技").performClick()
        compose.waitUntil(5000) { calls.any { it.endsWith("/tech") } }
        compose.onNodeWithText("预测测试 1").assertDoesNotExist()
        compose.onNodeWithText("全部").assertIsDisplayed().performClick()
        releaseResponse.countDown()
        compose.waitUntil(5000) { hub.predictions.events?.size == 1 && hub.metals["1D"] != null }
        compose.onNodeWithText("预测测试 1").assertIsDisplayed()
        assertEquals("all", hub.predictions.category)
    }

    @Test
    fun reachingPredictionFooterDoesNotCancelItsOwnRequest() {
        marketResponse = { path ->
            if (path.endsWith("/all/abc")) {
                releaseResponse.await(10, TimeUnit.SECONDS)
                events(1, 2)
            } else events(1, next = "abc")
        }
        hub.selected = "polymarket"
        compose.setContent { InfoHub(hub, start = false) }
        compose.waitUntil(5000) { calls.any { it.endsWith("/all/abc") } }
        compose.onNodeWithText("预测测试 1").assertIsDisplayed()
        compose
            .onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate))
            .assertIsDisplayed()
        releaseResponse.countDown()
        compose.waitUntil(5000) { hub.predictions.events?.size == 2 }
        compose.onNodeWithText("预测测试 2").assertIsDisplayed()
        assertEquals(1, calls.count { it.endsWith("/all/abc") })
    }

    @Test
    fun rssParseAddAndRestore() {
        compose.setContent { InfoHub(hub, start = false) }
        compose.onNodeWithText("订阅").performClick()
        compose.onNodeWithContentDescription("添加 RSS 频道").performClick()
        compose.onAllNodes(hasSetTextAction())[0].performTextInput("https://example.invalid/feed")
        compose.onNodeWithContentDescription("尝试解析名称").performClick()
        compose.waitUntil(5000) {
            compose.onAllNodesWithText("测试订阅").fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithContentDescription("保存").performClick()
        compose.waitUntil(5000) { hub.feeds["rss:https://example.invalid/feed"] != null }
        compose.runOnIdle {
            hub.activateChannels()
            val channel = hub.enabled.first()
            assertTrue(channel.rss)
            assertEquals("来自测试源", hub.feeds[channel.key]!!.rows("items").single().title)
        }
        assertEquals(1, calls.count { it == "POST rss-resource" })
    }

    @Test
    fun manualUploadAndRestoreKeepVersionAndOrder() =
        runBlocking(Dispatchers.Main) {
            hub.account.login(identity, "fixture")
            hub.activateChannels()
            hub.account.upload(encodeChannels(hub.channels))
            assertEquals("1", hub.account.local("version"))
            assertTrue(hub.enabled.any { it.code == "stock" })
            hub.restoreCloud()
            assertTrue(hub.enabled.none { it.code == "stock" })
            assertEquals(defaultChannels().map { it.id }, hub.channels.map { it.id })
            assertEquals("2", hub.account.local("version"))
            assertEquals(1, calls.count { it == "POST user/news-channel-config" })
            hub.account.logout()
        }

    @Test
    fun signOutRetainsLibraryAndChangingAccountIsIsolated() =
        runBlocking(Dispatchers.Main) {
            val account = hub.account
            suspend fun login(email: String) {
                identity = email
                account.login(email, "fixture")
                withTimeout(5000) { while (account.profile?.text("email") != email) delay(10) }
                hub.activateChannels()
            }
            login("a@example.invalid")
            hub.toggle(hub.enabled.first { it.id == "sspai" })
            account.saveOverview(Overview(showSectionTitles = true))
            account.logout()
            assertFalse(account.loggedIn)
            assertNotNull(account.overview)
            assertTrue(hub.enabled.none { it.id == "sspai" })
            login("b@example.invalid")
            assertTrue(account.local("channels").isEmpty())
            assertNull(account.overview)
            assertTrue(hub.channels.isEmpty())
            account.logout()
            login("a@example.invalid")
            assertEquals(true, account.overview?.showSectionTitles)
            assertFalse(hub.channels.first { it.id == "sspai" }.enabled)
            account.changeAutomatic(true)
            val conflict =
                runCatching { account.upload(encodeChannels(hub.channels), auto = true) }
                    .exceptionOrNull()
            assertTrue(conflict is HubError)
            assertFalse(account.automatic)
            assertFalse(calls.contains("POST user/news-channel-config"))
            expired = true
            account.refreshProfile()
            withTimeout(5000) { while (account.loggedIn) delay(10) }
            assertNotNull(account.overview)
            assertNull(account.profile)
        }
}
