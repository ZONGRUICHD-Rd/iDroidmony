package droidmony

import kotlin.math.abs
import kotlin.random.Random
import kotlin.test.*

class Tests {

    @Test fun settingsKeepWhatTheyDoNotKnow() { val s = Settings("a=1\nstart.auto=1\n#x=2\nb = c=d \n"); assertEquals("c=d", s["b"]); assertTrue(s.on(Settings.AUTOSTART)); s[Settings.AUTOSTART] = "0"; assertEquals("a=1\nb=c=d\n", s.toString()); s["a"] = "x\ny"; assertEquals("xy", s["a"]) }
    @Test fun serial() { val a = Identity.serial(Random(1)); assertEquals(16, a.length); assertFalse(Identity.wrong(Identity.SERIAL, a)); assertNotEquals(a, Identity.serial(Random(2))); assertTrue(Identity.wrong(Identity.SERIAL, "a b")); assertTrue(Identity.wrong("device.name", "x\ny")); assertFalse(Identity.wrong("device.name", "HUAWEI Pura 70 Pro+")) }
    @Test fun parameters() { val g = "const.hds.immersive_material_level = 1\n"; assertEquals("const.hds.immersive_material_level=0\nconst.a=2\n", Identity.first(g, Settings(), listOf("const.a" to "2", "persist.b" to "3"))); assertEquals("", Identity.first(g, Settings("glass=firmware\n"))); assertEquals("", Identity.first("", Settings()))
        assertEquals("const.product.name=My Phone\nconst.product.marketname=My Phone\nconst.product.model=ABC-1\n", Identity.first("", Settings("device.name=My Phone\ndevice.model=ABC-1\n"))) }
    @Test fun variant() { val all = mapOf("B-AL80" to "const.product.name=HUAWEI X+\n", "B-AL00" to "a=b\n", "B-AL10" to "const.product.name=HUAWEI X+\n"); fun of(t: String) = Identity.variant(all, Settings(t))
        assertEquals("B-AL10", of("firmware.model=X+\n")); assertEquals("B-AL00", of("firmware.model=X\n")); assertEquals("B-AL80", of("firmware.model=X+\ndevice.model=B-AL80\n")); assertEquals("B-AL10", of("firmware.model=X+\ndevice.model=Z\n")); assertEquals("", Identity.variant(emptyMap(), Settings())) }
    @Test fun cmdline() { assertEquals("a=b mode=c ohos.boot.sn=0 quiet\n", Identity.cmdline("a=b ohos.boot.sn=7  mode=c\n", Settings())); assertEquals("a=b ohos.boot.msh_zone=Asia/Tokyo ohos.boot.sn=0 quiet\n", Identity.cmdline("a=b ohos.boot.msh_zone=UTC", Settings(), "Asia/Tokyo"))
        val s = Settings("device.serial=DRMY1"); val a = Identity.cmdline("a=b", s, "", "B-AL10", "hw/cn"); assertEquals("a=b devmodel=B-AL10 certifiedModel=B-AL10 vendorcountry=hw/cn oemSn=DRMY1 ohos.boot.sn=DRMY1 quiet\n", a); assertEquals(a, Identity.cmdline(a, s, "", "B-AL10", "hw/cn")) }
    @Test fun looks() { for (l in Look.all) { var last = -1.0; for (i in 0..100) { val c = l.apply(i / 100.0, i / 100.0, i / 100.0, 1.0); val y = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; assertTrue(y >= last - 1e-9, "${l.id}: grey $i goes down"); last = y; assertTrue(c.all { it in 0.0..1.0 }); assertTrue(abs(c[0] - c[2]) < 0.04, "${l.id}: grey $i has a colour") } }
        val o = Look.of("off"); val c = o.apply(0.2, 0.5, 0.8, 1.0); assertTrue(abs(c[0] - 0.2) < 1e-6 && abs(c[1] - 0.5) < 1e-6 && abs(c[2] - 0.8) < 1e-6); val v = Look.of("vivid"); val a = v.apply(0.45, 0.5, 0.6, 1.0); assertTrue(a[2] - a[0] > 0.15); val z = v.apply(0.45, 0.5, 0.6, 0.0); assertTrue(abs(z[0] - 0.45) < 1e-9); assertEquals(17 * 17 * 17 * 4, v.table(1.0).size) }

    @Test fun adoptsBoth() {
        val t = "device.serial=DRMYAAAA\ndevice.name=Mine\npc.device.serial=DRMYBBBB\npc.device.name=Desk\nsystem=pc\npc.size=500\ncamera.on=0\n"
        val a = Fleet.adopt(t, "phone", "P"); val b = Fleet.adopt(t, "pc", "C")
        assertEquals("DRMYAAAA", a[Identity.SERIAL]); assertEquals("DRMYBBBB", b[Identity.SERIAL]); assertEquals("Mine", a["device.name"]); assertEquals("Desk", b["device.name"])
        assertTrue(b.pc); assertFalse(a.pc); assertEquals("500", b[Settings.SIZE]); assertFalse(a.on(Settings.CAMERA)); assertFalse(b.has("system"))
        val n = Fleet.beside(Device("msh-pc", b), "Third"); assertEquals("msh-pc", n[Settings.BASE]); assertNotEquals("DRMYBBBB", n[Identity.SERIAL]); assertEquals("", n["device.name"]); assertTrue(n.pc)
        assertEquals("msh-pc", Fleet.beside(Device("d1", n), "Fourth")[Settings.BASE]); assertEquals("d2", Fleet.fresh(listOf("msh", "d1", "d3"))); assertFalse(Fleet.valid("../x"))
    }
    @Test fun layout() {
        assertEquals(Fleet.How.SKIP, Fleet.how("data", true)); assertEquals(Fleet.How.SKIP, Fleet.how("dev", true)); assertEquals(Fleet.How.LINK, Fleet.how("system/lib64", true)); assertEquals(Fleet.How.DESCEND, Fleet.how("system/etc", true))
        assertEquals(Fleet.How.COPY, Fleet.how("sys_prod/etc/param/hw_defaults.para", false)); assertEquals(Fleet.How.LINK, Fleet.how("vendor/lib64", true)); assertEquals(Fleet.How.COPY, Fleet.how(".fake", true)); assertEquals(Fleet.How.LINK, Fleet.how("system/data", true))
        for (p in Fleet.own) if ('/' in p) assertTrue(p.substringBeforeLast('/') in Fleet.own, p)
    }
    @Test fun stages() {
        assertEquals(Stage.INIT, Stage.of(listOf("init"), false, false)); assertEquals(Stage.SERVICES, Stage.of(listOf("init", "samgr"), false, false)); assertEquals(Stage.PICTURE, Stage.of(listOf("render_service"), true, false)); assertEquals(Stage.READY, Stage.of(listOf(), true, true))
        val s = State(Stage.GRAPHICS, 77, mapOf(Stage.INIT to 1200L), Meter.Sample(119.5f, 12f, 1L shl 31, 5, 130), true); assertEquals(s, State.parse(s.toString())); assertEquals(State(), State.parse("")); assertEquals(1f, Stage.READY.part)
    }
    @Test fun meter() {
        val w = Meter.Power(); assertEquals(0f, w.watts(-3125, 4400, false)); assertEquals(2.2f, w.watts(-500000, 4400, false), .001f); assertTrue(w.watts(-3125, 4400, false) < 2.2f); assertEquals(-1f, w.watts(550781, 4400, true)); assertEquals(.01375f, w.watts(-3125, 4400, false), .0001f)
        val o = Meter.Power(); repeat(9) { assertEquals(0f, o.watts(-500, 4000, false)) }; assertEquals(2f, o.watts(-500, 4000, false), .001f)
        assertEquals(listOf(1, 2, 0, 0, 1), listOf("cpu-1-0-0", "gpuss-3", "cpu-hw-trip-0", "battery", "cpu-0-0-usr").map { Meter.sensor(it) }); assertEquals(52f, Meter.chip(listOf(1 to 50000L, 1 to 54000L, 1 to -273000L, 2 to 49000L))); assertEquals(0f, Meter.chip(emptyList()))
        assertEquals(30, Meter.ticks("12 (a) b) (x) S 1 2 3 4 5 6 7 8 9 10 10 20 0 0 20")); assertEquals(3072, Meter.own("VmRSS: 9 kB\nRssAnon:\t 1 kB\nVmSwap: 2 kB\n"))
        assertEquals(50f, Meter.load(mapOf(1 to 0L, 2 to 500L), mapOf(1 to 100L, 3 to 900L), 1000, 2)); assertEquals("1.5 KB", Meter.size(1536)); assertEquals("4.1 GB", Meter.size(4444444444)); assertEquals("0 B", Meter.size(0))
    }
    @Test fun link() {
        val s = Settings(); val real = "state=5\nsim=44010\nsimname=A\nnet=44010\nnetname=A\nlevel=3\ntype=13\nzone=32400\n"
        assertEquals(real, Link.sim(s, 0, real)); s["sim.0.type"] = "20"; s["sim.0.name"] = "My Net"; assertTrue(Link.sim(s, 0, real).contains("netname=My Net\nlevel=3\ntype=20\nzone=32400")); assertTrue(Link.sim(s, 0, "state=1\n").contains("sim=00101")); assertEquals(real, Link.sim(s, 1, real))
        assertEquals("", Link.wifi(s, "")); assertEquals(2, Link.mode(s, 2)); s[Settings.NET] = "wifi"; assertTrue(Link.wifi(s, "").contains("ssid=Droidmony Wi-Fi")); s[Settings.WIFI] = "家"; assertTrue(Link.wifi(s, "ssid=x\nrssi=-40\n").startsWith("ssid=家\nrssi=-40")); s[Settings.NET] = "mobile"; assertEquals("", Link.wifi(s, "ssid=x\n")); assertEquals(3, Link.mode(s, 2)); s[Settings.KIND] = "pc"; assertEquals(1, Link.mode(s, 2))
        assertFalse(Link.fits("あいうえおかきくけこさ", true)); assertTrue(Link.fits("あいうえお", true))
    }
    @Test fun logs() {
        val a = LogLine.parse("12-28 13:03:12.125   834  1152 E C01120/foundation/BMS: GoToFirstRow failed"); assertEquals(Level.ERROR, a.level); assertEquals("foundation/BMS", a.tag); assertEquals("GoToFirstRow failed", a.body); assertEquals("13:03:12.125", a.time)
        assertEquals(Level.WARN, LogLine.parse("[    4.149596] [pid=1][BEGET][WARNING][fstab_mount.c:942]Unsupported").level); assertTrue(a.matches(Level.WARN, "bms firstrow")); assertFalse(a.matches(Level.FATAL, "")); assertEquals("msh", LogLine.parse("12-28 13:03:12.125  1 2 I msh     : hello").tag)
        assertTrue(Params.valid("persist.sys.x_y", "1")); assertFalse(Params.valid("a b.c", "1")); assertFalse(Params.valid("abc", "1")); assertEquals(listOf("a.b" to "c = d"), Params.parse("# x.y=1\n    a.b = c = d\nz=1\n"))
        assertEquals(671, Params.token("""[{"processName":"x","tokenId":1},{"processName":"hdcd","APL":3,"tokenId":671,"dcaps":[]}]""")); assertNull(Params.token("[]"))
    }
    private fun term(s: String, c: Int = 10, r: Int = 4) = Term(c, r).also { it.feed(s) }
    @Test fun terminal() {
        assertEquals("ab\ncd", term("ab\r\ncd").text()); assertEquals("0123456789\nx", term("0123456789x").text()); assertEquals("1\n2\n3\n4\n5", term("1\r\n2\r\n3\r\n4\r\n5").text())
        val h = term("1\r\n2\r\n3\r\n4\r\n5"); assertEquals(1, h.history.size); assertEquals("a  d", term("abcd\u001b[1;2H  ").text()); assertEquals("ad", term("abcd\u001b[1;2H\u001b[2P").text()); assertEquals("a  bcd", term("abcd\u001b[1;2H\u001b[2@").text())
        val t = term("\u001b[1;38;5;196mA\u001b[48;2;1;2;3mB\u001b[0mC"); assertEquals(196, t.row(0).fg[0]); assertEquals(0x1010203, t.row(0).bg[1]); assertEquals(-1, t.row(0).fg[2]); assertEquals(1, t.row(0).look[0].toInt())
        val v = term("one\u001b[?1049h\u001b[2Jfull"); assertEquals(" ".repeat(3) + "full", v.row(0).text()); v.feed("\u001b[?1049l"); assertEquals("one", v.row(0).text()); assertEquals(3, v.x)
        val s = term("a\r\nb\r\nc\r\nd\u001b[2;3r\u001b[3;1H\n"); assertEquals("a\nc\n\nd", s.text()); s.feed("\u001b[2;1H\u001bM"); assertEquals("a\n\nc\nd", s.text())
        val w = term("日本"); assertEquals(4, w.x); assertEquals("日本", w.row(0).text()); val u = Term(10, 2); for (b in "é漢".encodeToByteArray()) u.feed(byteArrayOf(b)); assertEquals("é漢", u.row(0).text())
        var said = ""; Term(10, 4) { said += it }.feed("ab\u001b[6n\u001b]0;title\u0007c"); assertEquals("\u001b[1;3R", said); val z = term("1\r\n2\r\n3\r\n4"); z.resize(6, 2); assertEquals("1\n2\n3\n4", z.text()); assertEquals(1, z.y); term("\u001b[999999999;5H\u001b[;m\u001b[99999L\u001b[?9hX")
    }

    @Test fun threeFingers() {
        fun run(w: Int, h: Int, from: Pair<Float, Float>, by: Pair<Float, Float>, n: Int = 3): Pair<Int, Boolean> { val s = Swipe(1f); var opened = 0; fun p(k: Int, i: Int) = (from.first + 60 * i * (if (w > h) 0 else 1) + by.first * k / 10) to (from.second + 60 * i * (if (w > h) 1 else 0) + by.second * k / 10)
            for (c in 1..n) s.see(FloatArray(c) { p(0, it).first }, FloatArray(c) { p(0, it).second }, w, h, true, false); for (k in 1..10) if (s.see(FloatArray(n) { p(k, it).first }, FloatArray(n) { p(k, it).second }, w, h, false, false)) opened++
            val t = s.taken; s.see(FloatArray(1), FloatArray(1), w, h, false, true); assertFalse(s.taken); return opened to t }
        assertEquals(1 to true, run(400, 900, 80f to 60f, 0f to 200f)); assertEquals(0 to false, run(400, 900, 80f to 600f, 0f to 200f)) // from the middle: HarmonyOS' own
        assertEquals(0 to false, run(400, 900, 80f to 300f, 0f to -200f)); assertEquals(0 to false, run(400, 900, 80f to 60f, 200f to 20f)); assertEquals(0 to false, run(400, 900, 80f to 60f, 0f to 200f, 2)); assertEquals(0 to false, run(400, 900, 80f to 60f, 0f to 200f, 4))
        assertEquals(1 to true, run(900, 400, 40f to 80f, 200f to 0f)); assertEquals(0 to false, run(900, 400, 700f to 80f, -200f to 0f)); assertEquals(0 to false, run(900, 400, 40f to 80f, 0f to 200f)) // on its side: from the left only
    }

    @Test fun board() {
        val said = mutableListOf<String>(); val b = Board { k, on -> said += (if (on) "+" else "-") + k }
        fun told() = said.joinToString(" ").also { said.clear() }
        val all = Board.wide(false).flatten() + Board.wide(true).flatten() + Board.narrow(false).flatten() + Board.narrow(true).flatten()
        fun key(l: String) = all.first { it.low == l }
        fun tap(l: String) { b.press(0, key(l)); b.lift(0) }
        for (r in Board.wide(false) + Board.wide(true)) assertEquals(15f, Board.total(r)); for (p in listOf(false, true)) for (r in Board.narrow(p)) assertTrue(Board.total(r) <= 10f)
        for ((l, c) in listOf("a" to 30, "l" to 38, "z" to 44, "m" to 50, "p" to 25, "1" to 2, "0" to 11, "-" to 12, "=" to 13, "[" to 26, "]" to 27, ";" to 39, "'" to 40, "`" to 41, "\\" to 43, "," to 51, "/" to 53, "F1" to 59, "F10" to 68, "F11" to 87, "F12" to 88)) assertEquals(c, key(l).code, l)
        tap("a"); assertEquals("+30 -30", told())
        tap("⇧"); assertEquals("", told()); assertTrue(b.upper); tap("a"); tap("a"); assertEquals("+42 +30 -30 -42 +30 -30", told())                       // Shift for one key; never by itself
        tap("⇧"); tap("⇧"); assertTrue(b.locked); tap("a"); tap("s"); tap("⇧"); assertFalse(b.upper); assertEquals("+42 +30 -30 -42 +42 +31 -31 -42", told()) // it stays
        tap("⇧"); b.press(1, key("a")); b.press(2, key("s")); b.lift(1); b.lift(2); assertEquals("+42 +30 -42 +31 -30 -31", told())                             // quick typing: only the first is a capital
        b.press(1, key("Alt")); tap("Tab"); tap("Tab"); b.lift(1); assertEquals("+56 +15 -15 +15 -15 -56", told()); assertFalse(b.on(Board.ALT))              // held while others are typed
        tap("Ctrl"); tap("⇧"); tap("s"); assertEquals("+29 +42 +31 -31 -29 -42", told()); tap("Ctrl"); tap("Ctrl"); assertEquals("+29 -29", told()); tap("Win"); assertEquals("+125 -125", told()); tap("中/A"); assertEquals("+42 -42", told())
        b.press(1, key("Ctrl")); b.press(2, key("c")); b.reset(); assertEquals("+29 +46 -46 -29", told()); b.lift(2); b.lift(1); assertEquals("", told()); assertFalse(b.on(Board.CTRL))
        val w = Board.wide(false); assertEquals("Esc", Board.at(w, 0f, 0f).low); assertEquals("→", Board.at(w, 1f, 1f).low); assertEquals("a", Board.at(Board.narrow(false), 0f, .55f).low); assertEquals("l", Board.at(Board.narrow(false), 1f, .55f).low)
        tap("Fn"); assertTrue(b.fn); tap("#+="); assertTrue(b.signs); assertEquals("", told())
    }

    @Test fun licencesAreReadAndFlow() { val p = Licences.read("# x\n= @inside\nMesa|26|MIT|A, B|https://x|mesa.txt|@mesa\n\n= @libraries\n"); assertEquals(2, p.size); assertEquals("@inside", p[0].name); assertEquals("@mesa", p[0].list[0].about); assertEquals("mesa.txt", p[0].list.single().file); assertTrue(p[1].list.isEmpty())
        assertEquals(listOf("GNU GPL\nVersion 3", "The licenses for most software are designed to take away your freedom"), Licences.flow("      GNU GPL\n   Version 3\n\n  The licenses for most software are designed to take away your\nfreedom\n")) }
}
