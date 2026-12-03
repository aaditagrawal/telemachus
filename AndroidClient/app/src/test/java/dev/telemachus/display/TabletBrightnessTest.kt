package dev.telemachus.display

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class TabletBrightnessTest {
    @Test
    fun missingAndInvalidValuesPreserveSystemBrightness() {
        assertEquals(TabletBrightness.SYSTEM, TabletBrightness.saved(null))
        assertEquals(TabletBrightness.SYSTEM, TabletBrightness.saved(0))
        assertEquals(TabletBrightness.SYSTEM, TabletBrightness.saved(101))
        assertFalse(TabletBrightness.isValid(254))
        assertEquals(-1f, TabletBrightness.windowValue(TabletBrightness.SYSTEM), 0f)
    }

    @Test
    fun aRememberedLevelRoundTripsToTheReceiverWindow() {
        val saved = TabletBrightness.saved(37)
        assertEquals(37, saved)
        assertEquals(0.37f, TabletBrightness.windowValue(saved), 0.0001f)
        assertEquals(0.01f, TabletBrightness.windowValue(1), 0.0001f)
        assertEquals(1f, TabletBrightness.windowValue(100), 0.0001f)
    }
}
