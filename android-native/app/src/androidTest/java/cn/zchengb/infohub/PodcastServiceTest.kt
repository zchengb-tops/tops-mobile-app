package cn.zchengb.infohub

import android.content.ComponentName
import android.content.Context
import android.util.Base64
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.media3.common.MediaItem
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlinx.coroutines.*
import kotlinx.coroutines.guava.await
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PodcastServiceTest {
    @get:Rule val compose = createComposeRule()
    private val id = "local-test-silence"

    // Four seconds of unsigned 8-bit mono PCM. No network or microphone.
    private fun silence(): MediaItem {
        val samples = 32000
        val wav =
            ByteBuffer.allocate(44 + samples)
                .order(ByteOrder.LITTLE_ENDIAN)
                .put("RIFF".toByteArray())
                .putInt(36 + samples)
                .put("WAVEfmt ".toByteArray())
                .putInt(16)
                .putShort(1)
                .putShort(1)
                .putInt(8000)
                .putInt(8000)
                .putShort(1)
                .putShort(8)
                .put("data".toByteArray())
                .putInt(samples)
                .put(ByteArray(samples) { -128 })
        val uri = "data:audio/wav;base64," + Base64.encodeToString(wav.array(), Base64.NO_WRAP)
        return MediaItem.Builder().setMediaId(id).setUri(uri).build()
    }

    @Test
    fun controllerPlaysSeeksAndPersistsPausedPosition() {
        compose.setContent {}
        val app = ApplicationProvider.getApplicationContext<Context>()
        val prefs = app.getSharedPreferences("podcast", Context.MODE_PRIVATE)
        val key = "position." + accountKey(id)
        runBlocking(Dispatchers.Main) {
            val token = SessionToken(app, ComponentName(app, PodcastService::class.java))
            val future = MediaController.Builder(app, token).buildAsync()
            try {
                val player = withTimeout(6000) { future.await() }
                assertNull(player.currentMediaItem)
                player.setMediaItem(silence())
                player.prepare()
                player.play()
                withTimeout(8000) {
                    while (!player.isPlaying || player.currentPosition < 80) delay(20)
                }
                assertEquals(4000L, player.duration)
                player.seekTo(1500)
                withTimeout(4000) {
                    while (!player.isPlaying || player.currentPosition < 1580) delay(20)
                }
                player.pause()
                withTimeout(3000) { while (prefs.getLong(key, 0) < 1500) delay(20) }
                assertFalse(player.isPlaying)
                player.stop()
                player.clearMediaItems()
            } finally {
                MediaController.releaseFuture(future)
                prefs.edit().remove(key).apply()
            }
        }
    }
}
