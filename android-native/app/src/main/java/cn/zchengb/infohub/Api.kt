package cn.zchengb.infohub

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.IOException
import java.security.KeyStore
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.*
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONTokener

class HubError(val hint: String, val status: Int = 0) : IOException(hint)

val Throwable.hint: String
    get() = (this as? HubError)?.hint ?: "操作失败，请检查网络后重试"

class Credentials(context: Context, storage: String) {
    private val prefs = context.getSharedPreferences("$storage.session", Context.MODE_PRIVATE)
    private val alias = "$storage.Session"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let {
            return it
        }
        return KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(
                        alias,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                    )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build()
            )
            generateKey()
        }
    }

    fun read(): String? {
        val encoded = prefs.getString("session", null) ?: return null
        val bytes = Base64.decode(encoded, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        return cipher.doFinal(bytes, 12, bytes.size - 12).decodeToString()
    }

    fun save(token: String?) {
        val value =
            token?.let {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, key())
                Base64.encodeToString(cipher.iv + cipher.doFinal(it.toByteArray()), Base64.NO_WRAP)
            }
        if (!prefs.edit().putString("session", value).commit()) throw HubError("无法保存登录状态")
    }
}

class Api(
    base: String = BuildConfig.API_BASE,
    builder: OkHttpClient.Builder = OkHttpClient.Builder(),
) {
    private val root = base.toHttpUrl()
    private val client =
        builder
            .callTimeout(30, TimeUnit.SECONDS)
            .followRedirects(false)
            .retryOnConnectionFailure(false)
            .build()

    private val reads = client.newBuilder().retryOnConnectionFailure(true).build()

    suspend fun request(
        path: String,
        body: Json? = null,
        session: String? = null,
        query: Map<String, String> = emptyMap(),
        method: String = if (body == null) "GET" else "POST",
    ): Any {
        val url =
            root
                .newBuilder()
                .addPathSegments(path)
                .apply { query.forEach { (name, value) -> addQueryParameter(name, value) } }
                .build()
        // Only account operations can carry credentials. Public feeds and proxy calls never do.
        require(session == null || path.startsWith("user/") && path != "user/sign-in")
        val data = body?.toString()?.toRequestBody("application/json; charset=utf-8".toMediaType())
        return send(Request.Builder().url(url).method(method, data), session)
    }

    suspend fun changeProfile(name: String, avatar: ByteArray?, session: String): Json {
        val body = MultipartBody.Builder().setType(MultipartBody.FORM).addFormDataPart("name", name)
        if (avatar != null)
            body.addFormDataPart(
                "avatar",
                "avatar.png",
                avatar.toRequestBody("image/png".toMediaType()),
            )
        return send(
            Request.Builder()
                .url(root.newBuilder().addPathSegments("user/me").build())
                .patch(body.build()),
            session,
        )
            as Json
    }

    suspend fun events(category: String, cursor: String?): Json {
        require(category in categories)
        val url = root.newBuilder().encodedPath("/polymarket/api/events")
        if (category != "all" || cursor != null) url.addPathSegment(category)
        if (cursor != null) {
            require(validCursor.matches(cursor))
            url.addPathSegment(cursor)
        }
        return send(Request.Builder().url(url.build()), null) as Json
    }

    private suspend fun send(request: Request.Builder, session: String?) =
        suspendCancellableCoroutine<Any> { continuation ->
            if (session != null) request.header("Authorization", "Bearer $session")
            val input = request.build()
            val call = (if (input.method == "GET") reads else client).newCall(input)
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(
                object : Callback {
                    override fun onFailure(call: Call, e: IOException) {
                        continuation.resumeWithException(e)
                    }

                    override fun onResponse(call: Call, response: Response) {
                        try {
                            val value =
                                response.use {
                                    if (!it.isSuccessful) {
                                        val message =
                                            when (it.code) {
                                                401 ->
                                                    if (session == null) "验证码错误或已过期"
                                                    else "登录已过期，请重新登录"
                                                409 -> "云端配置已更新"
                                                429 -> "请求过于频繁，请稍后再试"
                                                else -> "请求失败（${it.code}），请稍后重试"
                                            }
                                        throw HubError(message, it.code)
                                    }
                                    val raw = it.body?.string().orEmpty()
                                    if (raw.isBlank()) Json.NULL else JSONTokener(raw).nextValue()
                                }
                            continuation.resume(value)
                        } catch (error: Exception) {
                            continuation.resumeWithException(error)
                        }
                    }
                }
            )
        }
}
