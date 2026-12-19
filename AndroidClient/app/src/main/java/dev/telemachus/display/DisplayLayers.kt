package dev.telemachus.display

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.util.AttributeSet
import android.view.View
import androidx.core.graphics.withClip
import androidx.core.graphics.withTranslation

/** A small isometric display stack. Only animate while a visible panel is searching. */
class DisplayLayers(
    context: Context,
    attrs: AttributeSet,
) : View(context, attrs) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val accent = context.getColor(R.color.accent)
    private val halo = RadialGradient(58f, 30f, 120f, 0x46FF6120, Color.TRANSPARENT, Shader.TileMode.CLAMP)
    private val face =
        Path().apply {
            moveTo(2f, 20f)
            lineTo(43f, 1f)
            quadTo(46f, -0.4f, 49f, 1f)
            lineTo(114f, 31f)
            quadTo(118f, 33f, 114f, 35f)
            lineTo(73f, 54f)
            quadTo(70f, 55.4f, 67f, 54f)
            lineTo(2f, 24f)
            quadTo(-2f, 22f, 2f, 20f)
        }
    private val rim =
        Path().apply {
            moveTo(0f, 22f)
            lineTo(0f, 28f)
            quadTo(0f, 29f, 2f, 30f)
            lineTo(67f, 60f)
            quadTo(70f, 61.4f, 73f, 60f)
            lineTo(114f, 41f)
            quadTo(116f, 40f, 116f, 39f)
            lineTo(116f, 33f)
            close()
        }
    private var gap = 20f
    private val motion =
        ValueAnimator.ofFloat(24f, 14f).apply {
            duration = 1250
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            addUpdateListener {
                gap = it.animatedValue as Float
                invalidate()
            }
        }

    var searching = false
        set(value) {
            if (field == value) return
            field = value
            updateMotion(isShown)
        }

    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        updateMotion(isVisible)
    }

    private fun updateMotion(visible: Boolean) {
        if (visible && searching && ValueAnimator.areAnimatorsEnabled()) {
            if (!motion.isStarted) motion.start()
        } else {
            motion.cancel()
            gap = 20f
            invalidate()
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val scale = minOf(width / 172f, height / 132f)
        canvas.translate(width * 0.54f, height / 2f)
        canvas.scale(scale, scale)
        canvas.translate(-58f, -30f)

        paint.shader = halo
        canvas.drawPaint(paint)
        paint.shader = null
        paint.strokeWidth = 0.6f
        paint.color = 0x17FFFFFF
        for (x in -240..360 step 48) {
            canvas.drawLine(x - 216f, -71f, x + 216f, 131f, paint)
            canvas.drawLine(x + 216f, -71f, x - 216f, 131f, paint)
        }
        paint.color = 0x65FFFFFF
        for (x in -16..132 step 148) {
            for (y in -22..82 step 104) {
                canvas.drawLine(x - 4f, y.toFloat(), x + 4f, y.toFloat(), paint)
                canvas.drawLine(x.toFloat(), y - 4f, x.toFloat(), y + 4f, paint)
            }
        }
        canvas.withTranslation(y = gap) {
            drawPlate(this, 0xFFBABABA.toInt(), 0xFF707070.toInt(), outline = !searching)
        }
        drawPlate(canvas, 0xFFF5F4F1.toInt(), 0xFFB8B8BA.toInt(), outline = !searching)
        canvas.translate(0f, -gap)
        drawPlate(canvas, accent, 0xFFDB4208.toInt())
        paint.color = 0xA0000000.toInt()
        paint.strokeWidth = 1.6f
        canvas.drawLine(88f, 50f, 97f, 45.8f, paint)
        canvas.scale(0.88f, 0.88f, 58f, 27.5f)
        paint.color = 0x99FFFFFF.toInt()
        paint.strokeWidth = 0.9f
        paint.style = Paint.Style.STROKE
        canvas.drawPath(face, paint)
        paint.style = Paint.Style.FILL
    }

    private fun drawPlate(
        canvas: Canvas,
        surface: Int,
        edge: Int,
        outline: Boolean = false,
    ) {
        if (outline) {
            paint.color = 0xCC191A1D.toInt()
            canvas.drawPath(face, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 1f
            paint.color = surface
            paint.alpha = 204
            canvas.drawPath(face, paint)
            paint.style = Paint.Style.FILL
            return
        }
        paint.color = edge
        canvas.drawPath(rim, paint)
        canvas.withClip(70f, 30f, 116f, 61f) {
            paint.color = 0x39000000
            drawPath(rim, paint)
        }
        paint.color = surface
        canvas.drawPath(face, paint)
    }
}
