package droidmony

/** How far a start has come. The runtime's process writes it to run/state, the pages read it. */
enum class Stage {
    OFF, PREPARE, INIT, SERVICES,
    GRAPHICS, PICTURE, READY,
    STOPPING, RECOVERY;

    val busy get() = this in PREPARE..PICTURE
    /** 0 to 1 on the way to READY. */
    val part get() = when { this == OFF -> 0f; this in PREPARE..READY -> ordinal / READY.ordinal.toFloat(); else -> 1f }

    companion object {
        /** From the programs that run, whether something was drawn, and whether HarmonyOS says it is done. */
        fun of(programs: Collection<String>, drawn: Boolean, done: Boolean): Stage = when {
            done && drawn -> READY
            drawn -> PICTURE
            programs.any { it == "render_service" } -> GRAPHICS
            programs.any { it == "samgr" } -> SERVICES
            else -> INIT
        }
    }
}

/** run/state: what the runtime's process tells the pages, once a second or so. */
data class State(val stage: Stage = Stage.OFF, val since: Long = 0, val took: Map<Stage, Long> = emptyMap(), val meter: Meter.Sample = Meter.Sample(), val asleep: Boolean = false) {
    override fun toString() = "stage=${stage.name}\nsince=$since\n" + took.entries.joinToString("") { "took.${it.key.name}=${it.value}\n" } + (if (asleep) "asleep=1\n" else "") + meter.lines()

    companion object {
        fun parse(t: String): State {
            val s = Settings(t); val stage = Stage.entries.firstOrNull { it.name == s["stage"] } ?: Stage.OFF
            return State(stage, s["since"].toLongOrNull() ?: 0, Stage.entries.mapNotNull { g -> s["took." + g.name].toLongOrNull()?.let { g to it } }.toMap(), Meter.Sample.parse(s), s["asleep"] == "1")
        }
    }
}
