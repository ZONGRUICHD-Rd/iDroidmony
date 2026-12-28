package droidmony

/**
 * Three fingers that call Droidmony's menu over HarmonyOS: on an upright screen from the upper part downwards, on one that lies on its side from the left part to the right.
 * Until it is sure, HarmonyOS gets the fingers as always; anywhere else three fingers stay its own (it takes screenshots that way).
 */
class Swipe(private val density: Float) {
    private var x = FloatArray(0); private var y = FloatArray(0); private var watching = false
    /** The fingers belong to the menu until the last one is lifted. */
    var taken = false; private set

    /** After each change of the fingers; `lifted`: this was the last one, `fresh`: a finger came or went. True once, when the menu shall open. */
    fun see(px: FloatArray, py: FloatArray, width: Int, height: Int, fresh: Boolean, lifted: Boolean): Boolean {
        if (lifted) { watching = false; taken = false; return false }
        if (taken) return false
        val wide = width > height
        if (fresh) { watching = px.size == 3 && (if (wide) px.all { it < width * .4f } else py.all { it < height * .4f }); x = px.copyOf(); y = py.copyOf(); return false }
        if (!watching || px.size != 3) return false
        var most = 0f; var least = Float.MAX_VALUE; var aside = 0f
        for (i in 0..2) { val along = if (wide) px[i] - x[i] else py[i] - y[i]; val across = if (wide) py[i] - y[i] else px[i] - x[i]; most = maxOf(most, along); least = minOf(least, along); aside = maxOf(aside, if (across < 0) -across else across) }
        if (least < 28 * density || most < 40 * density || aside > most * .7f) return false
        taken = true; watching = false; return true
    }
}
