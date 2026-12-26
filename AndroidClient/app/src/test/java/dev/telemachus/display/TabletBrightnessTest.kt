package dev.telemachus.display

import android.app.AppOpsManager
import android.os.Process
import android.provider.Settings
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.DataInputStream
import java.io.OutputStream
import java.net.ServerSocket
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TabletBrightnessTest {
    private val context get() = RuntimeEnvironment.getApplication()
    private val resolver get() = context.contentResolver
    private val key = Settings.System.SCREEN_BRIGHTNESS

    private fun allowChanges(allowed: Boolean) {
        val ops = requireNotNull(context.getSystemService(AppOpsManager::class.java))
        shadowOf(ops).setMode(
            AppOpsManager.OPSTR_WRITE_SETTINGS,
            Process.myUid(),
            context.packageName,
            if (allowed) AppOpsManager.MODE_ALLOWED else AppOpsManager.MODE_ERRORED,
        )
        assertEquals(allowed, Settings.System.canWrite(context))
    }

    @Test
    fun mapsSliderToSystemBrightnessRange() {
        assertEquals(3, TabletBrightness.toSystemValue(1))
        assertEquals(255, TabletBrightness.toSystemValue(100))
        assertEquals(37, TabletBrightness.fromSystemValue(TabletBrightness.toSystemValue(37)))
    }

    @Test
    fun noPreferenceReportsCurrentLevelWithoutChangingIt() {
        allowChanges(true)
        assertNull(TabletBrightness.applyAndRead(context, null))
        Settings.System.putInt(resolver, key, 68)
        assertEquals(27, TabletBrightness.applyAndRead(context, null))
        assertEquals(68, Settings.System.getInt(resolver, key))
    }

    @Test
    fun remembersOnlySuccessfulWritesAndRestoresThemOnReconnect() {
        val mode = Settings.System.SCREEN_BRIGHTNESS_MODE
        Settings.System.putInt(resolver, mode, Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC)
        allowChanges(true)
        assertEquals(37, TabletBrightness.applyAndRead(context, 37))
        assertEquals(94, Settings.System.getInt(resolver, key))
        allowChanges(false)
        Settings.System.putInt(resolver, key, 239)
        assertNull(TabletBrightness.applyAndRead(context, 90))
        assertNull(TabletBrightness.applyAndRead(context, null))
        assertEquals(239, Settings.System.getInt(resolver, key))
        allowChanges(true)
        assertEquals(37, TabletBrightness.applyAndRead(context, null))
        assertEquals(94, Settings.System.getInt(resolver, key))
        assertEquals(Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC, Settings.System.getInt(resolver, mode))
    }

    @Test
    fun deniedClientDoesNotOfferOrAcceptBrightness() {
        allowChanges(false)
        session { input, output ->
            output.write(byteArrayOf(13, 14, 51))
            assertEquals(-1, input.read())
        }
    }

    @Test
    fun legacyHostIgnoringOfferDoesNotRestoreBrightness() {
        allowChanges(true)
        TabletBrightness.applyAndRead(context, 37)
        Settings.System.putInt(resolver, key, 68)
        session { input, output ->
            assertEquals(13, input.read())
            output.write(3)
            assertEquals(-1, input.read())
        }
        assertEquals(68, Settings.System.getInt(resolver, key))
    }

    // Golden transcript shared with StreamingServerLifecycleTests on macOS.
    @Test
    fun negotiatedBrightnessAndRevocationOverUsbAndWireless() {
        for (wireless in listOf(false, true)) {
            allowChanges(true)
            context.getSharedPreferences("tablet_display", 0).edit().clear().apply()
            Settings.System.putInt(resolver, key, 68)
            session(wireless) { input, output ->
                assertEquals(13, input.read())
                output.write(13)
                assertEquals(0x0E1B, input.readUnsignedShort()) // [14, 27]
                output.write(byteArrayOf(13, 14, 0, 14, 101, 14, 51))
                assertEquals(0x0E33, input.readUnsignedShort()) // [14, 51]
                assertEquals(130, Settings.System.getInt(resolver, key))
                allowChanges(false)
                output.write(byteArrayOf(14, 82))
                assertEquals(0x0E00, input.readUnsignedShort()) // [14, 0]
                assertEquals(130, Settings.System.getInt(resolver, key))
            }
        }
    }

    private fun session(
        wireless: Boolean = false,
        exchange: (DataInputStream, OutputStream) -> Unit,
    ) {
        ServerSocket(0).use { server ->
            server.soTimeout = 5000
            val client = StreamClient("127.0.0.1", server.localPort, context)
            client.onTabletBrightness = { level ->
                client.reportTabletBrightness(TabletBrightness.applyAndRead(context, level))
            }
            val worker = Executors.newSingleThreadExecutor()
            try {
                val job =
                    worker.submit {
                        if (wireless) client.connectWireless(ByteArray(32), "test") else client.connect()
                    }
                server.accept().use { peer ->
                    peer.soTimeout = 5000
                    val input = DataInputStream(peer.getInputStream())
                    val output = peer.getOutputStream()
                    if (wireless) {
                        val request = ByteArray(41)
                        input.readFully(request)
                        assertArrayEquals(AuthHandshake.encodeRequest(ByteArray(32), "test"), request)
                        output.write("SSWR\u0000".toByteArray())
                    }
                    val first = input.read()
                    assertEquals(8, if (first == 9) input.read() else first)
                    assertEquals(12, input.read())
                    exchange(input, output)
                }
                job.get(5, TimeUnit.SECONDS)
                assertFalse(client.brightnessActive)
            } finally {
                client.disconnect()
                worker.shutdownNow()
            }
        }
    }
}
