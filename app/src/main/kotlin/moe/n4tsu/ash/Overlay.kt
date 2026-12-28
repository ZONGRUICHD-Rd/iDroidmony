package moe.n4tsu.ash

import android.content.Context
import android.graphics.*
import android.view.MotionEvent
import android.view.View
import droidmony.*
import droidmony.State

/** The numbers over HarmonyOS' picture: a small plate that can be moved with a finger; a tap makes it small or large. Everything beside it goes to HarmonyOS. */
class Overlay(c: Context, private val say: Say) : View(c) {
    private val d = resources.displayMetrics.density; private var s = State(); private var large = true
    private val plate = Paint(1).apply { color = 0xc4141318.toInt() }; private val line = Paint(1).apply { style = Paint.Style.STROKE; strokeWidth = 1.6f * d; strokeJoin = Paint.Join.ROUND; color = 0xffd0bcff.toInt() }
    private val big = Paint(1).apply { color = -1; textSize = 20 * d; typeface = Typeface.create("sans-serif-medium", Typeface.BOLD); fontFeatureSettings = "tnum" }
    private val small = Paint(1).apply { color = 0xffcac4d0.toInt(); textSize = 11 * d; fontFeatureSettings = "tnum" }
    private val past = FloatArray(48); private val path = Path()

    fun show(n: State) { s = n; System.arraycopy(past, 1, past, 0, past.size - 1); past[past.size - 1] = n.meter.fps; requestLayoutIfNeeded(); invalidate() }
    private var shape = 0
    private fun rows(): List<String> { val m = s.meter; if (s.stage != Stage.READY) return listOf(say(s.stage.text)); if (!large) return emptyList()
        return listOf("CPU ${m.cpu.toInt()}%   ${Meter.size(m.memory)}", (if (m.chip > 0) "SoC ${m.chip.toInt()}℃" else say(R.string.battery, "${"%.1f".format(m.heat)}℃")) + "   " + (if (m.fed) (say(R.string.plugged_in)) else if (m.watts > 0) "${"%.1f".format(m.watts)} W" else "– W"), "↓${Meter.size(m.down)}/s  ↑${Meter.size(m.up)}/s") }
    private fun requestLayoutIfNeeded() { val k = rows().size * 2 + if (large) 1 else 0; if (k != shape) { shape = k; requestLayout() } }
    override fun onMeasure(w: Int, h: Int) { val r = rows().size; setMeasuredDimension(((if (r == 0) 84 else 172) * d).toInt(), ((34 + (if (large) 26 else 0) + r * 15 + 6) * d).toInt()) }

    override fun onDraw(c: Canvas) {
        c.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), 16 * d, 16 * d, plate); val f = "${s.meter.fps.toInt()}"; var y = 25 * d; c.drawText(f, 12 * d, y, big); c.drawText("FPS", 16 * d + big.measureText(f), y, small)
        if (large) { val most = maxOf(60f, past.max()); val h = 20 * d; val w = width - 24 * d; path.rewind(); for (i in past.indices) { val px = 12 * d + w * i / (past.size - 1); val py = y + 6 * d + h * (1 - past[i] / most); if (i == 0) path.moveTo(px, py) else path.lineTo(px, py) }; c.drawPath(path, line); y += 26 * d }
        for (t in rows()) { y += 15 * d; c.drawText(t, 12 * d, y, small) }
    }

    private var ox = 0f; private var oy = 0f; private var moved = false
    @android.annotation.SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean { val p = parent as View; when (e.actionMasked) {
        MotionEvent.ACTION_DOWN -> { ox = e.rawX - x; oy = e.rawY - y; moved = false }
        MotionEvent.ACTION_MOVE -> { val nx = (e.rawX - ox).coerceIn(0f, maxOf(0f, (p.width - width).toFloat())); val ny = (e.rawY - oy).coerceIn(0f, maxOf(0f, (p.height - height).toFloat())); if (kotlin.math.hypot(nx - x, ny - y) > 6 * d || moved) { moved = true; x = nx; y = ny } }
        MotionEvent.ACTION_UP -> if (!moved) { large = !large; requestLayout(); invalidate() }
    }; return true }
}
