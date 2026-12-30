package moe.n4tsu.ash

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.*
import android.view.*
import droidmony.Board
import droidmony.Key
import kotlin.math.*

/**
 * The keyboard over HarmonyOS' picture, called from the three-finger menu (droidmony.Board says what the keys do). Material 3 Expressive in the colours of the phone's wallpaper; drawn by hand like the sleep
 * screen, as Compose would come into HarmonyOS' process with it. Its bar moves it up and down, so that it need not cover the field one types into. Beside it all touches go to HarmonyOS as always.
 */
@SuppressLint("ViewConstructor")
class Keys(c: Context, say: Say, private val tell: Tell) : View(c) {
    fun interface Tell { fun key(code: Int, down: Boolean) }
    private val d = resources.displayMetrics.density; private val board = Board { k, on -> tell.key(k, on) }
    private fun tone(id: Int) = context.getColor(id)
    private val primary = tone(android.R.color.system_accent1_200); private val onPrimary = tone(android.R.color.system_accent1_800)
    private val ground = tone(android.R.color.system_neutral1_900); private val plain = tone(android.R.color.system_neutral1_700); private val other = tone(android.R.color.system_accent2_700); private val ink = tone(android.R.color.system_neutral1_50); private val quiet = tone(android.R.color.system_neutral2_300)
    private val fill = Paint(1); private val text = Paint(1).apply { textAlign = Paint.Align.CENTER; typeface = Typeface.create(Typeface.create("google-sans-flex", Typeface.NORMAL), 500, false) }
    private val mark = Paint(1).apply { style = Paint.Style.STROKE; strokeWidth = 2.5f * d; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
    private val path = Path(); private val area = RectF(); private val box = RectF()
    private val bar = 30 * d; private val edge = 8 * d; private val gap = 2.5f * d
    private var rows: List<List<Key>> = Board.wide(false); private var wide = true
    private val under = HashMap<Int, Key>(); private val glow = HashMap<Int, Float>(); private var last = 0L   // fingers on keys; keys that still shine
    private var mover = -1; private var from = 0f; private var hiding = -1; private var top = false

    /** On the screen, or on its way there. */
    var shown = false; private set

    init { visibility = GONE; contentDescription = say(R.string.on_screen_keyboard); elevation = 6 * d; outlineProvider = object : ViewOutlineProvider() { override fun getOutline(v: View, o: Outline) = o.setRoundRect(0, 0, v.width, v.height, 28 * d) } }

    fun show(on: Boolean) {
        if (on == shown) return; shown = on; animate().cancel()
        if (on) { val first = visibility != VISIBLE; visibility = VISIBLE; if (first) { alpha = 0f; post { translationY = rest() + (if (top) -1 else 1) * height * .4f; settle() } } else settle() }
        else { letGo(); animate().alpha(0f).translationY(rest() + (if (top) -1 else 1) * height * .4f).setDuration(180).withEndAction { if (!shown) visibility = GONE }.start() }
    }
    private fun settle() { animate().alpha(1f).translationY(rest()).setDuration(320).setInterpolator(android.view.animation.PathInterpolator(.2f, 0f, 0f, 1f)).start() }
    /** It lies at the lower edge; how far up it stands from there. */
    private fun rest(): Float { val p = parent as? View ?: return 0f; return if (top) -(p.height - height - 2 * edge) else 0f }
    /** All keys up: the window is left, or the keyboard goes. */
    fun letGo() { board.reset(); under.clear(); mover = -1; hiding = -1; invalidate() }

    override fun onMeasure(w: Int, h: Int) {
        val pw = MeasureSpec.getSize(w).toFloat(); val ph = MeasureSpec.getSize(h).toFloat(); wide = pw > ph && pw >= 560 * d; arrange()
        val hole = rootWindowInsets?.getInsets(WindowInsets.Type.displayCutout()); val room = pw - 2 * max(hole?.left ?: 0, hole?.right ?: 0) - 2 * edge
        val high = min((if (wide) 52 else 50) * d, (ph * .64f - bar - edge) / rows.size); setMeasuredDimension(min(room, (if (wide) 960 else 560) * d).toInt(), (bar + edge + high * rows.size).toInt())
    }
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { area.set(edge, bar, w - edge, h - edge); letGo(); if (shown) post { animate().cancel(); alpha = 1f; translationY = rest() } }
    private fun arrange() { rows = if (wide) Board.wide(board.fn) else Board.narrow(board.signs) }

    override fun onDraw(c: Canvas) {
        val now = System.nanoTime(); val t = if (last == 0L) 0f else (now - last) / 1e9f; last = now
        fill.color = ground; fill.alpha = 244; c.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), 28 * d, 28 * d, fill)
        fill.color = quiet; fill.alpha = if (mover >= 0) 255 else 130; val m = (if (mover >= 0) 28 else 20) * d; c.drawRoundRect(width / 2f - m, bar / 2 - 2 * d, width / 2f + m, bar / 2 + 2 * d, 2 * d, 2 * d, fill)
        mark.color = if (hiding >= 0) primary else quiet; val hx = width - 34 * d; path.rewind(); path.moveTo(hx - 6 * d, bar / 2 - 2 * d); path.lineTo(hx, bar / 2 + 4 * d); path.lineTo(hx + 6 * d, bar / 2 - 2 * d); c.drawPath(path, mark)

        val high = area.height() / rows.size; val unit = area.width() / rows.maxOf { Board.total(it) }; val size = min(high * .42f, 19 * d); val upper = board.upper
        rows.forEachIndexed { n, r -> var x = area.centerX() - Board.total(r) * unit / 2; for (k in r) {
            box.set(x + gap, area.top + n * high + gap, x + k.width * unit - gap, area.top + (n + 1) * high - gap); x += k.width * unit
            val on = board.on(k.code); val s = if (on) 1f else glow[k.code] ?: 0f; val round = 10 * d + (box.height() / 2 - 10 * d) * s; val special = k.low.length != 1 || k.low[0].code > 126
            fill.color = mix(if (special && k.low.isNotEmpty()) other else plain, primary, s); c.drawRoundRect(box, round, round, fill)
            text.color = mix(ink, onPrimary, s); val said = if (k.letter || k.low.length == 1 && !special) (if (upper) k.high else k.low) else k.low
            text.textSize = if (k.low.length > 1) size * .72f else size; text.measureText(said).let { val fits = box.width() - 6 * d; if (it > fits) text.textSize *= fits / it }
            c.drawText(said, box.centerX(), box.centerY() - (text.ascent() + text.descent()) / 2, text)
            if (!k.letter && k.high != k.low && !upper && box.width() > 26 * d) { text.textSize = size * .55f; text.color = mix(quiet, onPrimary, s); c.drawText(k.high, box.right - 8 * d, box.top + 5 * d - text.ascent() * .8f, text) } // what Shift gives
            if (k.code == Board.SHIFT && board.locked) { mark.color = onPrimary; c.drawLine(box.centerX() - 7 * d, box.bottom - 6 * d, box.centerX() + 7 * d, box.bottom - 6 * d, mark) }
        } }
        val down = under.values.map { it.code }; var more = false; for (k in glow.keys.toList()) if (k !in down) { val v = glow.getValue(k) - t / .16f; if (v <= 0) glow.remove(k) else { glow[k] = v; more = true } }
        if (more) postInvalidateOnAnimation() else last = 0L
    }
    private fun mix(a: Int, b: Int, t: Float): Int {
        fun p(s: Int) = ((a shr s and 255) + ((b shr s and 255) - (a shr s and 255)) * t).toInt()
        return Color.rgb(p(16), p(8), p(0)) }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val i = e.actionIndex; val id = e.getPointerId(i)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> if (shown) { val x = e.getX(i); val y = e.getY(i); when {
                y < bar && x > width - 68 * d -> hiding = id
                y < bar -> if (mover < 0) { mover = id; from = e.rawYOf(i) - translationY; animate().cancel(); alpha = 1f }
                else -> { val k = Board.at(rows, (x - area.left) / area.width(), (y - area.top) / area.height()); under[id] = k; glow[k.code] = 1f; performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); board.press(id, k); if (k.code == Board.FN || k.code == Board.SIGNS) arrange() } } }
            MotionEvent.ACTION_MOVE -> e.findPointerIndex(mover).let { if (mover >= 0 && it >= 0) { val p = parent as View; translationY = (e.rawYOf(it) - from).coerceIn(-(p.height - height).toFloat(), 0f) } }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> { lift(id); if (id == hiding) { hiding = -1; if (e.getY(i) < bar * 1.5f) { performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); show(false); tell.key(0, false) } }; if (id == mover) { mover = -1; top = -translationY > ((parent as View).height - height) / 2f; settle() } }
            MotionEvent.ACTION_CANCEL -> { letGo(); if (shown) settle() }
        }
        invalidate(); return true
    }
    private fun lift(id: Int) { if (under.remove(id) != null) board.lift(id) }
    private fun MotionEvent.rawYOf(i: Int) = getRawY(i)
}
