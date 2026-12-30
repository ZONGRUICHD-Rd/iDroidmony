package moe.n4tsu.ash.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import moe.n4tsu.ash.*
import moe.n4tsu.ash.R
import droidmony.*
import kotlinx.coroutines.*

/** The second tab: what belongs to Droidmony and not to one container. */
@Composable fun SettingsPage(open: (String) -> Unit) { val c = LocalContext.current; val l = LocalLive.current; var s by remember { mutableStateOf(Store.app(c)) }; val home = androidx.activity.compose.LocalActivity.current as? Home; val g = rememberLeave(); val v = remember { c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: "" }
    val sizes by produceState(emptyMap<String, Long>(), l.devices.map { it.id }) { val m = LinkedHashMap<String, Long>(); for (d in l.devices) { m[d.id] = withContext(Dispatchers.IO) { Installer.size(c, Store.folder(c, d.id)) }; value = LinkedHashMap(m) } }
    val own = remember { Limits.maker(c) }; val yes = allowed(true); val no = allowed(false)
    Page(t(R.string.settings), null, large = true) { p -> Column(p) {
        Surface(Modifier.fillMaxWidth(), RoundedCornerShape(36.dp), MaterialTheme.colorScheme.primaryContainer) { Box(Modifier.padding(24.dp)) { Head("Droidmony", t(R.string.version_settings, v), { Logo(64.dp) }) } }
        Group(t(R.string.start)) { switch(R.drawable.ic_play_arrow, t(R.string.start_the_last_container_with), null, s.on(Settings.AUTOSTART)) { Store.app(c, Settings.AUTOSTART, if (it) "1" else "0"); s = Store.app(c) } }
        Group(t(R.string.menu_over_harmonyos), t(R.string.if_three_fingers_already_do_settings)) {
            choice(R.drawable.ic_menu, t(R.string.open_it_with), listOf("swipe" to l.t(R.string.n_3_fingers), "button" to l.t(R.string.button), "both" to l.t(R.string.both)), s[Settings.MENU]) { Store.app(c, Settings.MENU, it); s = Store.app(c) } }
        Group(t(R.string.storage)) { for (d in l.devices) info(if (d.pc) R.drawable.ic_laptop_mac else R.drawable.ic_phone_android, d.name, sizes[d.id]?.let { Meter.size(it) } ?: "…"); info(R.drawable.ic_storage, l.t(R.string.free_in_android), Meter.size(l.free)) }
        Group(t(R.string.androids_permissions), t(R.string.location_is_only_for_the)) {
            tap(R.drawable.ic_battery_full, l.t(R.string.battery_limit), if (g.battery) l.t(R.string.no_limit) else l.t(R.string.limited_harmonyos_can_stop_with)) { Limits.openBattery(c) }
            if (own != null) maker(l) { Limits.openMaker(c) }
            tap(R.drawable.ic_account_tree, l.t(R.string.limit_on_processes), if (g.processes) l.t(R.string.no_limit) else l.t(R.string.limited_harmonyos_can_end_halfway)) { open("processes") }
            tap(R.drawable.ic_notifications, l.t(R.string.notifications), if (g.note) yes else no) { if (g.note) Limits.details(c) else askNotes(home) }; tap(R.drawable.ic_camera, l.t(R.string.camera_and_microphone), if (g.media) yes else no) { if (g.media) Limits.details(c) else askMedia(home) }
            tap(R.drawable.ic_wifi, l.t(R.string.name_of_the_wi_fi), if (g.wifi) yes else no) { if (g.wifi) Limits.details(c) else askWifi(home) }; tap(R.drawable.ic_settings, l.t(R.string.all_in_androids_settings)) { Limits.details(c) } }
        Group(t(R.string.about_droidmony), t(R.string.runs_harmonyos_own_programs_as)) {
            tap(R.drawable.ic_license, l.t(R.string.licenses), "AGPL-3.0") { open("licenses") }
            tap(R.drawable.ic_restart_alt, l.t(R.string.go_through_the_setup_again)) { open("setup") } }
    } } }
