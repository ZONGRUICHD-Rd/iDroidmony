// Droidmony on iPhone and iPad: gets the firmware, starts the virtual machine, shows its screen.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// English and Chinese, as the phone is set.
func t(_ en: String, _ zh: String) -> String { zhPhone ? zh : en }
private let zhPhone = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false

@main struct DroidmonyApp: App {
    @UIApplicationDelegateAdaptor(Turner.self) private var turner; @StateObject private var m = Machine(); @StateObject private var s = Setup(); @Environment(\.scenePhase) private var phase
    var body: some Scene { WindowGroup { Root().environmentObject(m).environmentObject(s).tint(blue) }.onChange(of: phase) { p in m.seen(p == .active); if p == .active { m.rest(false); m.tellTime(); m.tellBattery(); Parcels.it.deliver(m) } else if p == .background { m.rest(true) } } }
}

struct Root: View {
    @EnvironmentObject var m: Machine
    var body: some View { ZStack { if m.state == .off { Home() } else { Lying(on: m.lies) { Running() }.ignoresSafeArea() } }.onAppear { let machine = m; Turner.onBackground = { [weak machine] in machine?.rest(true) } }.onOpenURL { u in if u.isFileURL { Parcels.it.add([u], m) } }.onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in m.tellBattery() }.onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in m.tellBattery() } }
}

/// Getting the firmware onto the phone.
final class Setup: ObservableObject {
    @Published var installed = Files.installed;     @Published var busy = false;     @Published var done: Double = 0;     @Published var speed = "";     @Published var trouble: String?;     @Published var about = (try? String(contentsOf: Files.about, encoding: .utf8)) ?? ""
    private let lock = NSLock(); private var source: Source?, cancelled = false
    /// Another HarmonyOS was chosen, which may be of the other kind.
    func look() { guard !busy else { return }; installed = Files.installed; about = (try? String(contentsOf: Files.about, encoding: .utf8)) ?? ""; trouble = nil }
    func take(_ make: @escaping () throws -> Source) {
        guard !busy else { return }; let kind = Boxes.kind, room = Firmware.offer(kind).room; busy = true; trouble = nil; done = 0; speed = ""; lock.lock(); source = nil; cancelled = false; lock.unlock(); UIApplication.shared.isIdleTimerDisabled = true
        DispatchQueue.global(qos: .userInitiated).async {
            var bad: String?, info = ""
            do {
                if Files.free > 0, Files.free < room { throw Trouble(t("Not enough room: \(size(room)) are needed, \(size(Files.free)) are free.", "空间不足：需要\(size(room))，可用\(size(Files.free))。")) }
                let s = try make(); self.lock.lock(); self.source = s; let stop = self.cancelled; self.lock.unlock(); if stop { s.cancel(); throw CancellationError() }
                let p = try Firmware.look(s); if let k = Firmware.kind(p.model), k != kind { throw Trouble(k == .pc ? t("This is the firmware of a computer. Choose “Computer” first.", "这是电脑版的固件，请先选择“电脑版”。") : t("This is the firmware of a phone. Choose “Phone” first.", "这是手机版的固件，请先选择“手机版”。")) }; Files.remove(Files.about(kind)); var last = Date(), was: Int64 = 0
                try Firmware.unpack(s, p, kind, to: Files.home) { n in let now = Date(), dt = now.timeIntervalSince(last); if dt > 0.5 { let v = Double(n - was) / dt; last = now; was = n; let left = v > 0 ? Int(Double(p.packed - n) / v / 60) + 1 : 0; DispatchQueue.main.async { self.done = Double(n) / Double(p.packed); self.speed = "\(size(Int64(v)))/s · " + t("about \(left) min left", "约剩\(left)分钟") } } }
                if kind == .pc { Spare.trim(Files.image("sys_prod", kind)) }
                info = "\(p.model.split(separator: ";").first ?? "") \(p.version)"; try info.write(to: Files.about(kind), atomically: true, encoding: .utf8)
            } catch is CancellationError { bad = "" } catch { bad = error.localizedDescription }
            self.lock.lock(); self.source = nil; self.lock.unlock()
            if bad != nil { for n in Firmware.wanted { Files.remove(Files.home.appendingPathComponent(kind.mark + n + ".part")) } }
            DispatchQueue.main.async { self.busy = false; self.look(); if let bad, !bad.isEmpty { self.trouble = bad }; UIApplication.shared.isIdleTimerDisabled = false } }
    }
    func stop() { lock.lock(); cancelled = true; let s = source; lock.unlock(); s?.cancel() }
    func erase() { guard !busy else { return }; Files.remove(Files.data); Apps.forget(Settings.box, choice: false); UserDefaults.standard.removeObject(forKey: "installed-\(Settings.box)") }
    /// The firmware of the kind that is chosen, and every HarmonyOS made with it.
    func remove() { guard !busy else { return }; let k = Boxes.kind; for n in Firmware.wanted { Files.remove(Files.image(n, k)) }; Files.remove(Files.about(k)); Apps.offer = [:]; for b in Boxes.all.reversed() where Boxes.kind(b) == k { Boxes.remove(b) }; look() }
}
func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

struct Running: View {
    @EnvironmentObject var m: Machine; @State private var menu = false; @State private var typing = false; @AppStorage("board") private var board = false; @AppStorage("pad") private var pad = false; @State private var logs = false; @State private var hint = true; @State private var sheet: Tool?; @AppStorage("gauge") private var gauge = false; @ObservedObject private var parcels = Parcels.it
    enum Tool: Identifiable { case install, files, shell; var id: Self { self } }
    var body: some View {
        ZStack { Color.black; ScreenBox(machine: m, typing: m.lies ? .constant(false) : $typing, pads: m.lies && pad && m.state == .running, active: !menu && !logs && sheet == nil && m.state == .running && !m.asleep) { open(true) }.onAppear { if m.lies { typing = board } }.onChange(of: typing) { v in if m.lies { board = v } } // a computer's keyboard is there again the next time
            if typing, m.lies, m.state == .running, !m.asleep { BoardBox(machine: m) { typing = false } }
            if m.asleep, m.state == .running { VStack(spacing: 8) { Image(systemName: "moon.fill").font(.largeTitle); Text(t("HarmonyOS' screen is off. Tap to wake it.", "HarmonyOS已熄屏，轻点唤醒。")) }.foregroundColor(.gray).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black).onTapGesture { m.press(116) } }
            if case .starting = m.state, let f = m.film { FilmBox(file: f) { Films.bad($0); m.film = nil }.id(f).transition(.opacity) }
            switch m.state {
            case .starting(let s): GeometryReader { g in VStack { Spacer(); Starting(words: s, again: m.again, boot: m.boot, logs: { logs = true }, close: m.close) }.frame(maxWidth: .infinity).padding(.bottom, g.size.height * 0.16) } // between the film's two names
            case .stopping: Wait(t("HarmonyOS is switching off", "HarmonyOS正在关机"), "", nil)
            case .ended: VStack(spacing: 24) { Wait(t("HarmonyOS is switched off", "HarmonyOS已关机"), t("To start it again, open iOSmony again: iOS lets the emulator run once at a time.", "再次启动需要重新打开iOSmony：模拟器在应用的一次运行中只能启动一次。"), "power"); Button { exit(0) } label: { Text(t("Close iOSmony", "关闭iOSmony")).padding(.horizontal, 12) }.glassy(true).controlSize(.large) }
            case .failed(let e): VStack(spacing: 24) { Wait(t("HarmonyOS did not start", "HarmonyOS未能启动"), e, "exclamationmark.triangle"); HStack(spacing: 12) { Button(t("Logs", "日志")) { logs = true }.glassy(); Button(t("Close iOSmony", "关闭iOSmony")) { exit(0) }.glassy(true) }.controlSize(.large) }
            default: if hint { note(t("Three fingers down from the top: menu", "三指从顶部下滑：打开菜单"), "hand.draw").onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { withAnimation { hint = false } } } } }
            if gauge, m.state == .running { Gauge() }
            if !parcels.note.isEmpty { note(parcels.note, "plus.app") }
            if case .starting = m.state, !menu { VStack { HStack { Spacer(); Button { open(true) } label: { Image(systemName: "ellipsis").font(.title3.weight(.medium)).foregroundColor(.white).frame(width: 44, height: 44).glass(Circle(), live: true) }.buttonStyle(.plain).accessibilityLabel(t("Menu", "菜单")).padding(20).padding(.top, 36) }; Spacer() } }
            if menu { Panel(typing: $typing, gauge: $gauge, close: { open(false) }, show: { sheet = $0 }, logs: { logs = true }).transition(.opacity) }
        }.environment(\.colorScheme, .dark)
        .statusBar(hidden: true).persistentHidden().onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onChange(of: m.state) { s in if s == .running { parcels.deliver(m) } }.onChange(of: m.asleep) { if $0, !m.lies { typing = false } }.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in if !m.lies, typing, !logs, sheet == nil { typing = false } }
        .sheet(isPresented: $logs) { LogsPage() }.sheet(item: $sheet) { p in switch p { case .install: InstallPage(); case .files: FilesPage(); case .shell: ShellPage() } }
    }
    private func open(_ on: Bool) { withAnimation(.easeOut(duration: 0.2)) { menu = on } }
    /// A few words at the upper edge, over the picture.
    private func note(_ s: String, _ sign: String) -> some View { VStack { Label(s, systemImage: sign).font(.footnote).foregroundColor(.white).padding(.horizontal, 16).padding(.vertical, 11).glass(Capsule()).padding(.top, m.lies ? 14 : 70).padding(.horizontal, 24); Spacer() }.allowsHitTesting(false).transition(.opacity) }
}

/// What three fingers open: round buttons of glass over HarmonyOS' picture, as in iOS' Control Centre.
struct Panel: View {
    @EnvironmentObject var m: Machine; @Binding var typing: Bool; @Binding var gauge: Bool; let close: () -> Void, show: (Running.Tool) -> Void, logs: () -> Void; @State private var off = false; @AppStorage("pad") private var pad = false
    private var runs: Bool { m.state == .running }
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: close).accessibilityLabel(t("Close the menu", "关闭菜单")).accessibilityAddTraits(.isButton)
            GlassGroup(gap: 8) { VStack(spacing: 22) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: m.lies ? 6 : 4), spacing: 20) {
                    key("arrow.uturn.backward", t("Back", "返回")) { m.press(158); close() }
                    key("speaker.minus.fill", t("Volume down", "音量减")) { m.press(114) }
                    key("speaker.plus.fill", t("Volume up", "音量加")) { m.press(115) }
                    key("lock.fill", t("Screen off", "锁屏")) { m.press(116); close() }
                    key("keyboard", t("Keyboard", "键盘"), on: typing) { typing.toggle(); close() }
                    if m.lies { key("rectangle.and.hand.point.up.left.fill", t("Touchpad", "触控板"), on: pad) { pad.toggle(); close() } }
                    if runs { key("plus.app", t("Install apps", "安装应用")) { close(); show(.install) }; key("folder.fill", t("Files", "文件")) { close(); show(.files) }; key("terminal.fill", t("Shell", "终端")) { close(); show(.shell) } }
                    key("gauge.with.needle", t("Figures", "性能信息"), on: gauge) { gauge.toggle(); close() }
                    key("doc.text", t("Logs", "日志")) { close(); logs() }
                    key("power", t("Switch off", "关机"), colour: .red) { off = true }
                }
                Button(action: close) { Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundColor(.white).frame(width: 52, height: 52).glass(Circle(), live: true) }.buttonStyle(.plain).accessibilityLabel(t("Close the menu", "关闭菜单"))
            } }.frame(maxWidth: m.lies ? 620 : 420).padding(.horizontal, 20).padding(.bottom, m.lies ? 22 : 44)
        }.accessibilityAddTraits(.isModal)
        .confirmationDialog(t("Switch HarmonyOS off?", "要关闭HarmonyOS吗？"), isPresented: $off, titleVisibility: .visible) { Button(t("Switch off", "关机"), role: .destructive) { close(); m.off() }; Button(t("Pull the plug", "强制断电"), role: .destructive) { close(); m.pull() }; Button(t("Cancel", "取消"), role: .cancel) {} } message: { Text(t("Pull the plug only when it no longer answers: what has not been saved is lost.", "只有在没有反应时才用“强制断电”，未保存的内容会丢失。")) }
    }
    private func key(_ sign: String, _ n: String, on: Bool = false, colour: Color = .white, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { VStack(spacing: 8) { Image(systemName: sign).font(.system(size: 22, weight: .medium)).foregroundColor(colour).frame(width: 62, height: 62).glass(Circle(), live: true, tint: on ? blue : nil); Text(n).font(.caption).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// What is going on, in the middle of the black screen. `sign` nil: it is still going on.
struct Wait: View {
    let a, b: String, sign: String?; init(_ a: String, _ b: String, _ sign: String?) { self.a = a; self.b = b; self.sign = sign }
    var body: some View { VStack(spacing: 14) { if let sign { Image(systemName: sign).font(.system(size: 44, weight: .light)).foregroundColor(.gray).padding(.bottom, 6) } else { ProgressView().controlSize(.large).tint(.white) }; Text(a).font(.title3.bold()).foregroundColor(.white); if !b.isEmpty { Text(b).font(.subheadline).foregroundColor(.gray).multilineTextAlignment(.center).frame(maxWidth: 320) } }.padding().allowsHitTesting(false) }
}
extension View { @ViewBuilder func persistentHidden() -> some View { if #available(iOS 16.0, *) { self.persistentSystemOverlays(.hidden).defersSystemGestures(on: .all) } else { self } } }
struct LogsPage: View {
    @EnvironmentObject var m: Machine; @State private var which = "machine.log"; @State private var text = ""; private let own = ["machine.log", "qemu.log", "last-machine.log", "last-qemu.log"]
    var body: some View { VStack(spacing: 0) {
        Picker("", selection: $which) { Text(t("Machine", "虚拟机")).tag("machine.log"); Text(t("Engine", "引擎")).tag("qemu.log"); Text(t("Last time", "上次")).tag("last-machine.log"); Text(t("Engine, last", "上次引擎")).tag("last-qemu.log"); if m.state == .running { Text("hilog").tag("hilog") } }.pickerStyle(.segmented).padding()
        ScrollView { Text(text.isEmpty ? t("Nothing yet", "暂无内容") : text).font(.system(size: 10, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).textSelection(.enabled) } }
        .onAppear(perform: load).onChange(of: which) { _ in load() }.toolbar { ToolbarItemGroup(placement: .primaryAction) { Button { UIPasteboard.general.string = text } label: { Label(t("Copy", "拷贝"), systemImage: "doc.on.doc") }; ShareLink(item: text) { Label(t("Share", "分享"), systemImage: "square.and.arrow.up") } } }.modifier(Close(n: t("Logs", "日志"))) }
    private func load() { text = ""; if which == "hilog" { m.run("hilog -x | tail -n 400", inside: true) { r in DispatchQueue.main.async { if which == "hilog" { text = r } } }; return }; let u = Files.logs.appendingPathComponent(which); guard let f = try? FileHandle(forReadingFrom: u) else { return }; let n = (try? f.seekToEnd()) ?? 0; try? f.seek(toOffset: n > 60000 ? n - 60000 : 0); text = String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self) }
}

struct AboutPage: View {
    private func project(_ n: String, _ licence: String, _ u: String) -> some View { Link(destination: URL(string: u)!) { HStack { Text(n).foregroundColor(.primary); Spacer(); Text(licence).font(.footnote).foregroundColor(.secondary); Image(systemName: "arrow.up.right").font(.footnote).foregroundColor(.secondary) } } }
    var body: some View { Form {
        Section { Head(name: "iOSmony", words: t("Version ", "版本 ") + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")) {} }.listRowBackground(Color.clear)
        Section { Link(destination: URL(string: "https://github.com/ZONGRUICHD-Rd/iOSmony")!) { Entry("globe", .blue, t("iOSmony on GitHub", "iOSmony项目主页")) }; Link(destination: URL(string: "https://github.com/ZONGRUICHD-Rd/iOSmony/issues")!) { Entry("exclamationmark.bubble.fill", .orange, t("Report a problem", "反馈问题")) } }
        Section(t("How it works", "工作原理")) { Text(t("On Android, HarmonyOS' programs run directly on the phone's own Linux kernel. iOS has none and lets no app start other programs, so here a small Linux runs in a virtual machine, and in it Droidmony's runtime with HarmonyOS. That costs speed.", "在Android上，HarmonyOS的程序直接运行在手机自己的Linux内核上。iOS没有Linux内核，也不允许应用启动其他程序，因此这里先在虚拟机里运行一个精简的Linux，再在其中用Droidmony的运行时启动HarmonyOS。代价是速度会慢一些。")).font(.subheadline).foregroundColor(.secondary) }
        Section { project("Droidmony", "AGPL-3.0", "https://github.com/NarYuki/Droidmony"); project("WindowsiOS", "GPL-2.0", "https://github.com/ammaarreshi/WindowsiOS"); project("Henge", "GPL-2.0", "https://github.com/Leviidev/Henge"); project("UTM / QEMU", "GPL-2.0", "https://github.com/utmapp/UTM/releases/tag/v5.0.3"); project("Linux", "GPL-2.0", "https://kernel.org"); project("Mesa", "MIT", "https://mesa3d.org") } header: { Text(t("Made with", "使用的项目")) } footer: { Text(t("Not made, endorsed or supported by HUAWEI or Apple.", "本软件与HUAWEI、Apple均无关联，也未获其认可或支持。")) }
    }.modifier(Close(n: t("About", "关于"))) }
}
