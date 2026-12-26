package cn.zchengb.infohub

import android.content.SharedPreferences
import androidx.compose.runtime.*
import java.security.MessageDigest
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

fun accountKey(email: String) =
    MessageDigest.getInstance("SHA-256")
        .digest(email.trim().lowercase().toByteArray())
        .joinToString("") { "%02x".format(it) }

class Account(
    private val prefs: SharedPreferences,
    private val credentials: Credentials,
    private val api: Api,
    private val scope: CoroutineScope,
) {
    private var token: String? = null
    private var pending: Job? = null
    private var overviewJob: Job? = null
    private val syncLock = Mutex()
    private var profileRevision = 0
    var owner by mutableStateOf(prefs.getString("owner", null) ?: "guest")
        private set

    var loggedIn by mutableStateOf(false)
        private set

    var profile by mutableStateOf<Json?>(null)
        private set

    var notice by mutableStateOf<String?>(null)
    var automatic by mutableStateOf(false)
        private set

    var lastSync by mutableStateOf("尚未同步")
        private set

    var overview by mutableStateOf(readOverview("layout"))
        private set

    var conflict by mutableStateOf<Pair<Overview, Int>?>(null)
        private set

    var syncFailed by mutableStateOf(false)
        private set

    fun local(name: String): String = prefs.getString("$owner.$name", null).orEmpty()

    fun save(name: String, value: String) {
        prefs.edit().putString("$owner.$name", value).apply()
    }

    private fun readOverview(key: String) =
        local(key)
            .takeIf { it.isNotBlank() }
            ?.let { runCatching { Overview.parse(Json(it)) }.getOrNull() }

    suspend fun restore() {
        token = withContext(Dispatchers.IO) { credentials.read() } ?: return
        loggedIn = true
        automatic = local("auto") == "true"
        lastSync = local("last").ifEmpty { "尚未同步" }
        refreshProfile()
    }

    fun refreshProfile() {
        val revision = ++profileRevision
        scope.launch {
            try {
                val value = authorized { api.request("user/me", session = it) as Json }
                if (revision != profileRevision) return@launch
                if (accountKey(value.text("email")) != owner) {
                    logout()
                    throw HubError("账号已更改，请重新登录")
                }
                profile = value
                reconcile()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                notice = error.hint
            }
        }
    }

    suspend fun login(email: String, code: String) {
        val result =
            api.request("user/sign-in", Json().put("email", email).put("verificationCode", code))
                as Json
        val key =
            result.text("accessToken").takeIf { it.isNotBlank() } ?: throw HubError("服务器未返回登录凭证")
        try {
            credentials.save(key)
        } catch (_: Exception) {
            throw HubError("无法安全保存登录凭证")
        }
        val next = accountKey(email)
        val saved = prefs.edit().putString("owner", next)
        if (owner == "guest") {
            for (field in listOf("channels", "layout", "rss", "selected")) {
                if (local(field).isNotEmpty() && !prefs.contains("$next.$field"))
                    saved.putString("$next.$field", local(field))
            }
        }
        saved.apply()
        owner = next
        token = key
        loggedIn = true
        overview = readOverview("layout")
        automatic = false
        save("auto", "false")
        lastSync = local("last").ifEmpty { "尚未同步" }
        refreshProfile()
    }

    fun logout() {
        credentials.save(null)
        token = null
        profileRevision++
        loggedIn = false
        profile = null
        changeAutomatic(false)
        lastSync = "尚未同步"
        // The local library remains readable after sign-out. Switching owners changes its
        // namespace.
    }

    private suspend fun <T> authorized(block: suspend (String) -> T): T {
        val expected = token ?: throw HubError("请先登录")
        try {
            val response = block(expected)
            currentCoroutineContext().ensureActive()
            if (expected != token) throw CancellationException()
            return response
        } catch (error: HubError) {
            if (expected != token) throw CancellationException()
            if (error.status == 401) {
                logout()
                notice = "登录已过期，请重新登录"
            }
            throw error
        }
    }

    suspend fun editProfile(input: String, avatar: ByteArray?) {
        val name = input.trim()
        if (
            name.codePointCount(0, name.length) !in 2..30 ||
                name.any { it.isISOControl() || it == '\u2028' || it == '\u2029' }
        )
            throw HubError("请输入 2 至 30 个字符的名字")
        val revision = ++profileRevision
        val updated = authorized { api.changeProfile(name, avatar, it) }
        if (revision != profileRevision) throw CancellationException()
        if (updated.text("name").isBlank() || accountKey(updated.text("email")) != owner)
            throw HubError("返回的资料无效")
        profile = updated
    }

    fun changeAutomatic(value: Boolean) {
        pending?.cancel()
        automatic = value && loggedIn
        save("auto", automatic.toString())
        reconcile()
    }

    fun queueSync(content: () -> String) {
        if (!automatic) return
        pending?.cancel()
        pending =
            scope.launch {
                delay(1000)
                try {
                    upload(content(), true)
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    notice = error.hint
                }
            }
    }

    fun markSynced(version: String) {
        lastSync = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy/MM/dd HH:mm"))
        save("version", version)
        save("last", lastSync)
    }

    suspend fun upload(content: String, auto: Boolean = false) {
        if (!auto) pending?.cancel()
        val expectedOwner = owner
        syncLock.withLock {
            if (expectedOwner != owner) throw CancellationException()
            if (auto) {
                val remote = authorized {
                    api.request("user/news-channel-config/version", session = it) as Json
                }
                if (remote.text("version") != local("version")) {
                    automatic = false
                    save("auto", "false")
                    reconcile()
                    throw HubError("云端订阅已更新，已暂停自动同步。请手动选择本机或云端配置")
                }
            }
            val updated = authorized {
                api.request("user/news-channel-config", Json().put("content", content), it) as Json
            }
            val version = updated.text("newVersion").ifEmpty { throw HubError("未确认同步版本") }
            markSynced(version)
        }
    }

    suspend fun download(): Pair<List<Channel>, String> {
        pending?.cancel()
        val expectedOwner = owner
        return syncLock.withLock {
            if (expectedOwner != owner) throw CancellationException()
            val info = authorized { api.request("user/news-channel-config", session = it) as Json }
            val content = info.text("content").ifBlank { throw HubError("云端还没有订阅配置，请先上传") }
            val channels =
                try {
                    decodeChannels(content)
                } catch (_: Exception) {
                    throw HubError("云端订阅格式无效，本机配置未更改")
                }
            channels to info.text("version")
        }
    }

    fun saveOverview(value: Overview) {
        overview = value
        save("layout", value.json().toString())
        reconcile()
    }

    private fun confirmed(value: Overview) {
        overview = value
        save("layout", value.json().toString())
        save("synced", value.json().toString())
        conflict = null
        syncFailed = false
    }

    fun useCloud() {
        conflict?.let { confirmed(it.first) }
    }

    fun reconcile(keepVersion: Int? = null) {
        overviewJob?.cancel()
        conflict = null
        syncFailed = false
        if (!automatic || !loggedIn) return
        overviewJob =
            scope.launch {
                try {
                    compareLayouts(keepVersion)
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    if (error is HubError && error.status == 409) {
                        try {
                            compareLayouts(null)
                            return@launch
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (_: Exception) {
                            syncFailed = true
                        }
                    } else syncFailed = true
                }
            }
    }

    private suspend fun compareLayouts(keepVersion: Int?) {
        val path = "user/overview-settings"
        val remote = authorized { api.request(path, session = it) as Json }
        val local = overview
        val previous = readOverview("synced")
        val version =
            if (remote.isNull("version") && remote.isNull("content")) null
            else remote.getInt("version").also { require(it >= 0) }
        if (version != null) {
            val cloud = Overview.parse(remote.getJSONObject("content"))
            if (local == null || previous == local || cloud == local) {
                confirmed(cloud)
                return
            }
            if (cloud != previous && keepVersion != version) {
                conflict = cloud to version
                return
            }
        }
        if (local == null) return
        val body = Json().put("content", local.json()).put("expectedVersion", version ?: Json.NULL)
        val result = authorized { api.request(path, body, it, method = "PUT") as Json }
        require(
            result.getInt("version") >= 0 &&
                Overview.parse(result.getJSONObject("content")) == local
        )
        confirmed(local)
    }
}
