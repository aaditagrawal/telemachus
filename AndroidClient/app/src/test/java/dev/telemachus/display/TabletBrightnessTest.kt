package dev.telemachus.display

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TabletBrightnessTest {
    @Test
    fun mapsSliderToSystemBrightnessRange() {
        assertEquals(3, TabletBrightness.toSystemValue(1))
        assertEquals(255, TabletBrightness.toSystemValue(100))
        assertEquals(37, TabletBrightness.fromSystemValue(TabletBrightness.toSystemValue(37)))
    }

    @Test
    fun missingOrInvalidPreferenceDoesNotWrite() {
        val writes = mutableListOf<Int>()
        val write: (Int) -> Boolean = { writes.add(it) }
        assertNull(TabletBrightness.restore(0, write))
        assertNull(TabletBrightness.restore(101, write))
        assertEquals(listOf<Int>(), writes)
    }

    @Test
    fun remembersOnlySuccessfulWritesAndRestoresThemOnReconnect() {
        var saved = 0
        TabletBrightness.change(36, { false }) { saved = it }
        assertEquals(0, saved)
        TabletBrightness.change(37, { true }) { saved = it }
        assertEquals(37, saved)
        val applied = mutableListOf<Int>()
        assertEquals(37, TabletBrightness.restore(saved) { applied.add(it) })
        assertEquals(listOf(37), applied)
        assertNull(TabletBrightness.restore(saved) { false })
    }
}
