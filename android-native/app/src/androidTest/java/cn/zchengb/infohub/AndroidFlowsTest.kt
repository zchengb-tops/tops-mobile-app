package cn.zchengb.infohub

import android.app.Application
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.util.concurrent.CopyOnWriteArrayList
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

    @Before
    fun prepare() {
        val client =
            OkHttpClient.Builder().addInterceptor { chain ->
                val request = chain.request()
                val path = request.url.encodedPath.removePrefix("/api/")
                calls.add(request.method + " " + path)
                val payload =
                    when (path) {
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
