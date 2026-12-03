package dev.telemachus.display

internal object TabletBrightness {
    const val CAPABILITY = 13
    const val LEVEL = 14
    const val SYSTEM = 255

    fun isValid(level: Int): Boolean = level in 1..100 || level == SYSTEM

    fun saved(level: Int?): Int = level?.takeIf(::isValid) ?: SYSTEM

    fun windowValue(level: Int): Float = if (level in 1..100) level / 100f else -1f
}
