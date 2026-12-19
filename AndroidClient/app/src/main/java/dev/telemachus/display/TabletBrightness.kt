package dev.telemachus.display

import android.content.Context
import android.provider.Settings
import kotlin.math.roundToInt

internal object TabletBrightness {
    const val CAPABILITY = 13
    const val LEVEL = 14

    fun isValid(level: Int): Boolean = level in 1..100

    fun toSystemValue(level: Int): Int = (level * 255f / 100f).roundToInt().coerceIn(1, 255)

    fun fromSystemValue(value: Int): Int = (value.coerceIn(1, 255) * 100f / 255f).roundToInt().coerceIn(1, 100)

    /** A null request starts a session. Report the actual level, or null if access is unavailable. */
    fun applyAndRead(
        context: Context,
        requested: Int?,
    ): Int? {
        if (!Settings.System.canWrite(context)) return null
        val prefs = context.getSharedPreferences("tablet_display", Context.MODE_PRIVATE)
        val level = requested ?: prefs.getInt("global_brightness", 0)
        val resolver = context.contentResolver
        val key = Settings.System.SCREEN_BRIGHTNESS
        return try {
            val target = if (isValid(level)) toSystemValue(level) else null
            val written = target != null && Settings.System.putInt(resolver, key, target)
            // Device policy can reject a change even when putInt reports success.
            val actual = Settings.System.getInt(resolver, key, -1)
            if (actual !in 0..255) return null
            if (requested != null && written && actual == target) {
                prefs.edit().putInt("global_brightness", requested).apply()
            }
            fromSystemValue(actual)
        } catch (_: SecurityException) {
            null
        }
    }
}
