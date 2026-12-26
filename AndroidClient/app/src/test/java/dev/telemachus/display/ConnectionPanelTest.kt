package dev.telemachus.display

import android.os.Looper
import android.view.View
import android.widget.TextView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28, 35])
@LooperMode(LooperMode.Mode.PAUSED)
class ConnectionPanelTest {
    @Test
    fun `switching to wireless clears the USB retry indicator and instructions`() {
        Robolectric.buildActivity(MainActivity::class.java).setup().use { controller ->
            val activity = controller.get()
            val title = activity.findViewById<TextView>(R.id.connectionTitle)
            val layers = activity.findViewById<DisplayLayers>(R.id.displayLayers)
            val wireless = activity.findViewById<View>(R.id.modeWireless)
            assertEquals(activity.getString(R.string.connect_over_usb), title.text)
            assertFalse(layers.searching)

            wireless.performClick()
            activity.findViewById<View>(R.id.modeUSB).performClick()
            activity.findViewById<View>(R.id.showAdvanced).performClick()
            assertEquals(activity.getString(R.string.looking_for_mac), title.text)
            assertTrue(layers.searching)
            assertEquals(
                activity.getString(R.string.check_searching),
                activity.findViewById<TextView>(R.id.checkMacServer).text,
            )

            wireless.performClick()
            shadowOf(Looper.getMainLooper()).idleFor(3, TimeUnit.SECONDS)
            assertFalse(layers.searching)
            assertEquals(activity.getString(R.string.connect_wirelessly), title.text)
            assertTrue(activity.findViewById<View>(R.id.wirelessScanButton).isShown)
            assertFalse(activity.findViewById<View>(R.id.checklistContainer).isShown)
        }
    }
}
