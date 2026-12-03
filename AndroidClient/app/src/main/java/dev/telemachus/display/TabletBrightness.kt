package dev.telemachus.display

import kotlin.math.roundToInt

internal object TabletBrightness {
    const val CAPABILITY = 13
    const val LEVEL = 14

    fun isValid(level: Int): Boolean = level in 1..100

    fun toSystemValue(level: Int): Int = (level * 255f / 100f).roundToInt().coerceIn(1, 255)

    fun fromSystemValue(value: Int): Int = (value.coerceIn(1, 255) * 100f / 255f).roundToInt().coerceIn(1, 100)

    fun restore(
        level: Int,
        write: (Int) -> Boolean,
    ): Int? = if (isValid(level) && write(level)) level else null

    fun change(
        level: Int,
        write: (Int) -> Boolean,
        remember: (Int) -> Unit,
    ) {
        if (isValid(level) && write(level)) remember(level)
    }
}
