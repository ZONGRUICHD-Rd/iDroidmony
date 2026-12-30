// Droidmony on iPhone and iPad: gets the firmware, starts the virtual machine, shows its screen.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// English and Chinese, as the phone is set.
func t(_ en: String, _ zh: String) -> String { zhPhone ? zh : en }
private let zhPhone = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
let blue = Color(red: 0.043, green: 0.341, blue: 0.816)

@main struct DroidmonyApp: App {
    @StateObject private var m = Machine(); @StateObject private var s = Setup(); @Environment(\.scenePhase) private var phase
    var body: some Scene { WindowGroup { Root().environmentObject(m).environmentObject(s).tint(blue) }.onChange(of: phase) { p in m.seen(p == .active); if p == .active { m.rest(false); m.tellTime(); m.tellBattery(); Parcels.it.deliver(m) } else if p == .background { m.rest(true) } } }
}

struct Root: View {
    @EnvironmentObject var m: Machine
    var body: some View { ZStack { if m.state == .off { Home() } else { Running().ignoresSafeArea() } }.onOpenURL { u in if u.isFileURL, Parcels.wanted(u) { Parcels.it.add([u], m) } }.onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in m.tellBattery() }.onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in m.tellBattery() } }
}

/// Getting the firmware onto the phone.
final class Setup: ObservableObject {
    @Published var installed = Files.installed;     @Published var busy = false;     @Published var done: Double = 0;     @Published var speed = "";     @Published var trouble: String?;     @Published var about = (try? String(contentsOf: Files.about, encoding: .utf8)) ?? ""
    private var source: Source?
    func take(_ make: @escaping () throws -> Source) {
        guard !busy else { return }; busy = true; trouble = nil; done = 0; speed = ""; UIApplication.shared.isIdleTimerDisabled = true
        DispatchQueue.global(qos: .userInitiated).async {
            var bad: String?, info = ""
            do {
                if Files.free > 0, Files.free < Firmware.room { throw Trouble(t("Not enough room: \(size(Firmware.room)) are needed, \(size(Files.free)) are free.", "空间不足：需要\(size(Firmware.room))，可用\(size(Files.free))。")) }
                let s = try make(); DispatchQueue.main.async { self.source = s }; let p = try Firmware.look(s); Files.remove(Files.about); var last = Date(), was: Int64 = 0
                try Firmware.unpack(s, p, to: Files.home) { n in let now = Date(), dt = now.timeIntervalSince(last); if dt > 0.5 { let v = Double(n - was) / dt; last = now; was = n; let left = v > 0 ? Int(Double(p.packed - n) / v / 60) + 1 : 0; DispatchQueue.main.async { self.done = Double(n) / Double(p.packed); self.speed = "\(size(Int64(v)))/s · " + t("about \(left) min left", "约剩\(left)分钟") } } }
                info = "\(p.model.split(separator: ";").first ?? "") \(p.version)"; try info.write(to: Files.about, atomically: true, encoding: .utf8)
            } catch is CancellationError { bad = "" } catch { bad = error.localizedDescription }
            if bad != nil { for n in Firmware.wanted { Files.remove(Files.home.appendingPathComponent(n + ".part")) } }
            DispatchQueue.main.async { self.busy = false; self.source = nil; self.installed = Files.installed; if let bad { self.trouble = bad.isEmpty ? nil : bad } else { self.about = info }; UIApplication.shared.isIdleTimerDisabled = false } }
    }
    func stop() { source?.cancel() }
    func erase() { Files.remove(Files.data); UserDefaults.standard.removeObject(forKey: "installed-\(Settings.box)") }
    func remove() { for n in Firmware.wanted { Files.remove(Files.image(n)) }; Files.remove(Files.about); for b in Boxes.all.reversed() { Boxes.remove(b) }; installed = false; about = "" }
}
func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

struct Home: View {
    @EnvironmentObject var m: Machine; @EnvironmentObject var s: Setup; @State private var pick = false; @State private var ask = false; @State private var address = ""; @State private var sheet: Page?; @State private var crashed = Files.has(Files.flag) && Files.before != "rest"; @State private var jit = Engine.jit; @State private var missing = false; @State private var slowly = false; @State private var newer = ""; @ObservedObject private var parcels = Parcels.it; @AppStorage("box") private var box = 0
    enum Page: Identifiable { case install, settings, memory, logs, about, boxes, roots; var id: Self { self } }
    var body: some View {
        NavigationView { ScrollView { VStack(spacing: 16) {
            if crashed { Card { Label(t("The last run ended unexpectedly", "上次运行意外结束"), systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundColor(.orange); Text(LastRun.it.words).font(.subheadline).foregroundColor(.secondary); Text(LastRun.it.numbers).font(.caption.monospacedDigit()).foregroundColor(.secondary); Button(t("Show the logs", "查看日志")) { sheet = .logs } } }
            if !newer.isEmpty { Card { HStack { Label(t("iDroidmony \(newer) is out", "iDroidmony \(newer)已发布"), systemImage: "arrow.down.circle.fill").font(.subheadline.bold()); Spacer(); Link(t("Look", "查看"), destination: News.page) } } }
            if s.busy { Card { Text(t("Fetching HarmonyOS", "正在获取HarmonyOS")).font(.headline); ProgressView(value: s.done); HStack { Text("\(Int(s.done * 100)) %"); Spacer(); Text(s.speed) }.font(.footnote.monospacedDigit()).foregroundColor(.secondary); Text(t("Keep iDroidmony open: iOS stops the download in the background.", "请保持iDroidmony在前台：切到后台时iOS会中断下载。")).font(.footnote).foregroundColor(.secondary); Button(t("Cancel", "取消"), role: .cancel) { s.stop() } } }
            else if s.installed { Card {
                HStack(spacing: 14) { Image(systemName: "iphone.gen3").font(.system(size: 34)).foregroundColor(blue); VStack(alignment: .leading, spacing: 2) { Text(Boxes.name(box)).font(.title2.bold()); Text(s.about).font(.subheadline).foregroundColor(.secondary) }; Spacer() }
                GeometryReader { g in Button { _ = g; if jit && !Settings.noJit { crashed = false; m.start(UIScreen.main.bounds.size) } else { slowly = true } } label: { Text(t("Start", "启动")).font(.headline).frame(maxWidth: .infinity).frame(height: 50) }.background(blue).foregroundColor(.white).clipShape(RoundedRectangle(cornerRadius: 14)) }.frame(height: 50)
                if jit { Label(Settings.noJit ? t("JIT is on, but switched off in the settings.", "JIT已启用，但在设置中被关闭。") : t("JIT is on: tap Start now. The app may stand still for a minute while the memory is prepared.", "JIT已启用，请现在点“启动”。准备内存时，应用可能会停住一分钟左右。"), systemImage: "bolt.fill").font(.footnote).foregroundColor(.green) }
                else { Text(t("JIT is off. Without it HarmonyOS is far too slow: on an iPhone 18 Pro it had not started after 40 minutes. StikDebug can switch JIT on; it then opens iDroidmony again, and you tap Start.", "JIT未启用。没有JIT时HarmonyOS慢到无法使用：在iPhone 18 Pro上40分钟仍未启动。可以用StikDebug启用JIT，它会重新打开iDroidmony，然后再点“启动”。")).font(.footnote).foregroundColor(.secondary)
                    HStack { Button(t("Switch JIT on with StikDebug", "用StikDebug启用JIT")) { ask4jit() }; Spacer(); Link(t("Get StikDebug", "获取StikDebug"), destination: Engine.helper) }.font(.subheadline)
                    if missing { Text(t("That did not work: StikDebug is not installed, or could not switch JIT on.", "没有成功：未安装StikDebug，或StikDebug未能启用JIT。")).font(.footnote).foregroundColor(.red) } } } }
            else { Card {
                Text(t("Get HarmonyOS", "获取HarmonyOS")).font(.title2.bold()); Text(t("iDroidmony contains nothing of HUAWEI's. The firmware of the \(Firmware.offer.name) (\(Firmware.offer.version)) comes straight from HUAWEI's server: \(size(Firmware.offer.size)) to download, \(size(Firmware.room)) on the phone.", "iDroidmony不包含HUAWEI的任何文件。\(Firmware.offer.name)的固件（\(Firmware.offer.version)）直接从HUAWEI服务器下载：下载量\(size(Firmware.offer.size))，占用空间\(size(Firmware.room))。")).font(.subheadline).foregroundColor(.secondary)
                Button { s.take { try NetSource(Firmware.offer.address) } } label: { Text(t("Download", "下载")).font(.headline).frame(maxWidth: .infinity).frame(height: 50).background(blue).foregroundColor(.white).clipShape(RoundedRectangle(cornerRadius: 14)) }
                HStack { Button(t("From a file…", "从文件导入…")) { pick = true }; Spacer(); Button(t("From an address…", "从网址下载…")) { ask = true } }.font(.subheadline) } }
            if let e = s.trouble { Card { Label(e, systemImage: "xmark.octagon.fill").foregroundColor(.red).font(.subheadline) } }
            Card { Row("plus.app", t("Install apps (HAP)", "安装HAP应用") + (parcels.items.isEmpty ? "" : t(" · \(parcels.items.count) waiting", " · \(parcels.items.count)个等待安装"))) { sheet = .install } }
            Card { Row("gearshape", t("Settings", "设置")) { sheet = .settings }; Divider(); Row("square.stack.3d.up", t("Several HarmonyOS", "多个HarmonyOS")) { sheet = .boxes }; Divider(); Row("checkmark.seal", t("Trusted publishers", "信任的发布者")) { sheet = .roots }; Divider(); Row("memorychip", t("More memory", "更多内存")) { sheet = .memory }; Divider(); Row("doc.text", t("Logs", "日志")) { sheet = .logs }; Divider(); Row("info.circle", t("About", "关于")) { sheet = .about } }
        }.padding().frame(maxWidth: 560).frame(maxWidth: .infinity) }.background(Color(.systemGroupedBackground).ignoresSafeArea()).navigationTitle("iDroidmony") }.navigationViewStyle(.stack)
        .fileImporter(isPresented: $pick, allowedContentTypes: [.zip, .data]) { r in if case .success(let u) = r { s.take { try FileSource(u) } } }
        .alert(t("Address of a full package", "完整固件包的网址"), isPresented: $ask) { TextField("https://update.dbankcdn.com/…", text: $address); Button(t("Download", "下载")) { let a = address; s.take { try NetSource(a) } }; Button(t("Cancel", "取消"), role: .cancel) {} }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in if jit != Engine.jit { jit.toggle() } } // the debugger comes when the app is already open
        .onAppear { parcels.look(); News.look { newer = $0 }; if UserDefaults.standard.bool(forKey: "startNow"), s.installed { m.start(UIScreen.main.bounds.size, plain: true) } } // for ios/tools/start.sh
        .confirmationDialog(t("Without JIT HarmonyOS takes hours to start, or never gets to its desktop.", "没有JIT时，HarmonyOS要几个小时才能启动，也可能一直进不了桌面。"), isPresented: $slowly, titleVisibility: .visible) {
            if jit { Button(t("Use JIT and start", "使用JIT启动")) { UserDefaults.standard.set(false, forKey: "noJit"); crashed = false; m.start(UIScreen.main.bounds.size) } } else { Button(t("Switch JIT on with StikDebug", "用StikDebug启用JIT"), action: ask4jit) }; Button(t("Start without JIT", "不用JIT，仍然启动"), role: .destructive) { crashed = false; m.start(UIScreen.main.bounds.size, plain: true) }; Button(t("Cancel", "取消"), role: .cancel) {} }
        .sheet(item: $sheet) { p in switch p { case .install: InstallPage(); case .settings: SettingsPage(); case .memory: MemoryPage(); case .logs: LogsPage(); case .about: AboutPage(); case .boxes: BoxesPage(); case .roots: RootsPage() } }
    }
    private func ask4jit() { missing = false; guard let u = Engine.ask else { return }; UIApplication.shared.open(u, options: [:]) { ok in if !ok { missing = true } } }
}
struct Card<C: View>: View { @ViewBuilder let c: C; var body: some View { VStack(alignment: .leading, spacing: 12) { c }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color(.secondarySystemGroupedBackground)).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) } }
struct Row: View { let i, n: String, f: () -> Void; init(_ i: String, _ n: String, _ f: @escaping () -> Void) { self.i = i; self.n = n; self.f = f }; var body: some View { Button(action: f) { HStack { Image(systemName: i).frame(width: 28).foregroundColor(blue); Text(n).foregroundColor(.primary); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundColor(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain) } }
struct Close: ViewModifier { @Environment(\.dismiss) var dismiss; let n: String; func body(content: Content) -> some View { NavigationView { content.navigationTitle(n).navigationBarTitleDisplayMode(.inline).toolbar { Button(t("Done", "完成")) { dismiss() } } }.navigationViewStyle(.stack) } }

struct Running: View {
    @EnvironmentObject var m: Machine; @State private var menu = false; @State private var typing = false; @State private var logs = false; @State private var hint = true; @State private var sheet: Tool?; @AppStorage("gauge") private var gauge = false; @ObservedObject private var parcels = Parcels.it
    enum Tool: Identifiable { case install, files, shell; var id: Self { self } }
    var body: some View {
        ZStack { Color.black; ScreenBox(machine: m, typing: $typing) { menu = true }
            if m.asleep, m.state == .running { VStack(spacing: 8) { Image(systemName: "moon.fill").font(.largeTitle); Text(t("HarmonyOS' screen is off. Tap to wake it.", "HarmonyOS已熄屏，轻点唤醒。")) }.foregroundColor(.gray).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black).onTapGesture { m.press(116) } }
            if case .starting = m.state, let f = m.film { FilmBox(file: f) { Films.bad($0); m.film = nil }.id(f).transition(.opacity) }
            switch m.state {
            case .starting(let s): GeometryReader { g in VStack { Spacer(); Starting(words: s, again: m.again, boot: m.boot, logs: { logs = true }, close: m.close) }.frame(maxWidth: .infinity).padding(.bottom, g.size.height * 0.16) } // between the film's two names
            case .stopping: Wait(t("HarmonyOS is switching off", "HarmonyOS正在关机"), "", true)
            case .ended: VStack(spacing: 20) { Wait(t("HarmonyOS is switched off", "HarmonyOS已关机"), t("To start it again, open iDroidmony again: iOS lets the emulator run once at a time.", "再次启动需要重新打开iDroidmony：模拟器在应用的一次运行中只能启动一次。"), false); Button(t("Close iDroidmony", "关闭iDroidmony")) { exit(0) }.buttonStyle(.borderedProminent) }
            case .failed(let e): VStack(spacing: 20) { Wait(t("HarmonyOS did not start", "HarmonyOS未能启动"), e, false); HStack { Button(t("Logs", "日志")) { logs = true }.buttonStyle(.bordered); Button(t("Close iDroidmony", "关闭iDroidmony")) { exit(0) }.buttonStyle(.borderedProminent) } }
            default: if hint { VStack { Text(t("Three fingers down from the top: menu", "三指从顶部下滑：打开菜单")).font(.footnote).padding(10).background(.ultraThinMaterial).clipShape(Capsule()).padding(.top, 70); Spacer() }.allowsHitTesting(false).onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { withAnimation { hint = false } } } } }
            if gauge, m.state == .running { Gauge() }
            if !parcels.note.isEmpty { VStack { Text(parcels.note).font(.footnote).multilineTextAlignment(.center).padding(10).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.top, 70).padding(.horizontal, 24); Spacer() }.allowsHitTesting(false) }
            if case .starting = m.state { VStack { HStack { Spacer(); Button { menu = true } label: { Image(systemName: "ellipsis.circle").font(.title2).padding(20) }.padding(.top, 36) }; Spacer() } }
        }
        .statusBar(hidden: true).persistentHidden().onAppear { UIApplication.shared.isIdleTimerDisabled = true }.onChange(of: m.state) { s in if s == .running { parcels.deliver(m) } }
        .sheet(isPresented: $logs) { LogsPage() }.sheet(item: $sheet) { p in switch p { case .install: InstallPage(); case .files: FilesPage(); case .shell: ShellPage() } }
        .confirmationDialog("iDroidmony · " + m.note, isPresented: $menu, titleVisibility: .visible) {
            if m.state == .running { Button(t("Install apps (HAP)", "安装HAP应用")) { sheet = .install } }; Button(typing ? t("Hide the keyboard", "收起键盘") : t("Keyboard", "键盘")) { typing.toggle() }; Button(t("Back", "返回")) { m.press(158) }; Button(t("Volume up", "音量加")) { m.press(115) }; Button(t("Volume down", "音量减")) { m.press(114) }; Button(t("Power button", "电源键")) { m.press(116) }; if m.state == .running { Button(t("Files", "文件")) { sheet = .files } }; Button(t("Shell", "终端")) { sheet = .shell }; Button(gauge ? t("Hide the figures", "隐藏性能信息") : t("Show the figures", "显示性能信息")) { gauge.toggle() }; Button(t("Logs", "日志")) { logs = true }
            Button(t("Switch off", "关机"), role: .destructive) { m.off() }; Button(t("Pull the plug", "强制断电"), role: .destructive) { m.pull() }; Button(t("Cancel", "取消"), role: .cancel) {} }
    }
}
struct Wait: View { let a, b: String, turn: Bool; init(_ a: String, _ b: String, _ turn: Bool) { self.a = a; self.b = b; self.turn = turn }; var body: some View { VStack(spacing: 14) { if turn { ProgressView().tint(.white) }; Text(a).font(.headline).foregroundColor(.white); Text(b).font(.footnote).foregroundColor(.gray).multilineTextAlignment(.center).frame(maxWidth: 300) }.padding().allowsHitTesting(false) } }
extension View { @ViewBuilder func persistentHidden() -> some View { if #available(iOS 16.0, *) { self.persistentSystemOverlays(.hidden).defersSystemGestures(on: .all) } else { self } } }

struct SettingsPage: View {
    @AppStorage("cool") var cool = false; @AppStorage("trim") var trim = false; @State private var less = false; @AppStorage("width") var width = Settings.width; @AppStorage("fps") var fps = 0; @AppStorage("moves") var moves = 1; @AppStorage("glass") var glass = 1; @AppStorage("memory") var memory = 0; @AppStorage("stored") var stored = 0; @AppStorage("cores") var cores = 0; @AppStorage("slow") var slow = 0; @AppStorage("graphics") var graphics = 1; @AppStorage("noJit") var noJit = false; @AppStorage("light") var light = true; @AppStorage("turns") var turns = 1; @AppStorage("noCamera") var noCamera = false; @AppStorage("noFilm") var noFilm = false; @AppStorage("oldDrivers") var old = false; @AppStorage("news") var news = true; @AppStorage("allApps") var all = false; @AppStorage("name") var name = ""; @AppStorage("model") var model = ""; @AppStorage("serial") var serial = ""; @EnvironmentObject var s: Setup; @State private var erase = false; @State private var remove = false
    var body: some View { Form {
        Section { Picker(t("Width", "宽度"), selection: $width) { ForEach([360, 480, 600, 720, 1080], id: \.self) { Text("\($0)") } }; Picker(t("Pictures per second", "每秒帧数"), selection: Binding(get: { fps == 0 ? Settings.fps : min(max(fps, 30), Settings.panel) }, set: { fps = $0 })) { ForEach([30, 60, 120].filter { $0 <= Settings.panel }, id: \.self) { Text("\($0)") } }; if Engine.has(.jit) { Picker(t("Drawing", "图形绘制"), selection: $graphics) { Text(t("Metal: MoltenVK", "Metal：MoltenVK")).tag(1); Text(t("Metal: KosmicKrisp, a trial", "Metal：KosmicKrisp（试验）")).tag(2); Text(t("Processors, slow", "处理器（较慢）")).tag(0) }; if graphics != 0 { Toggle(t("Animations", "动画效果"), isOn: Binding(get: { moves != 0 }, set: { moves = $0 ? 1 : 0 })); Picker(t("Liquid glass", "液态玻璃"), selection: $glass) { Text(t("Full", "完整")).tag(0); Text(t("As on the Pura 70", "与Pura 70相同")).tag(1); Text(t("Least, quickest", "最少（最快）")).tag(2) } } } } header: { Text(t("Screen", "屏幕")) } footer: { Text(t("Counts from the next start. Where HarmonyOS does not start or shows faults with Metal, let the processors draw.", "下次启动时生效。如果使用Metal时HarmonyOS无法启动或画面异常，请改用处理器绘制。")) }
        Section { Toggle(t("Keep the phone cool", "降低发热"), isOn: $cool) } footer: { Text(t("60 pictures in a second at most, and the virtual machine leaves more to the phone's efficient cores: less heat, a longer battery, a little less speed. A width of 720 instead of 1080 helps as well. When the phone gets hot the engine does the same by itself. Pictures per second count from the next start.", "最多每秒60帧，并让虚拟机更多使用手机的节能核心：发热和耗电更少，速度略慢。把宽度从1080改成720也有帮助。手机过热时引擎会自动改用节能核心。帧数在下次启动时生效。")) }
        Section { Picker(t("Memory", "内存"), selection: $memory) { Text(t("Automatic", "自动")).tag(0); ForEach([2048, 3072, 4096, 6144, 8192], id: \.self) { Text("\($0 / 1024) GB").tag($0) } }; Picker(t("Memory in a file", "用文件作内存"), selection: $stored) { Text(t("If needed", "需要时")).tag(0); Text(t("Always", "始终")).tag(1); Text(t("Never", "从不")).tag(2) }; Picker(t("Processor cores", "处理器核心"), selection: $cores) { Text(t("Automatic", "自动")).tag(0); ForEach([1, 2, 4, 6, 8], id: \.self) { Text("\($0)").tag($0) } }; Picker(t("Time in HarmonyOS", "HarmonyOS内的时间"), selection: $slow) { Text(t("Automatic", "自动")).tag(0); Text(t("Real", "真实速度")).tag(1); ForEach([2, 3, 4, 6, 8, 12], id: \.self) { Text("1/\($0)").tag($0) } }; if Engine.has(.jit) { Toggle(t("Never use JIT", "不使用JIT"), isOn: $noJit) } } header: { Text(t("Virtual machine", "虚拟机")) } footer: { Text(t("iOS ends apps that take too much memory. Memory in a file does not count, but it is slower and writes a lot to the phone's storage. HarmonyOS ends what does not answer in time; so that it does not take slowness for a fault, time runs slower for it.", "占用内存过多的应用会被iOS结束。用文件作内存不计入限额，但速度更慢，并会大量写入存储。HarmonyOS会结束响应超时的程序，为避免把缓慢误判为故障，虚拟机内的时间会走得慢一些。")) }
        Section { Toggle(t("One brightness for both", "与手机共用亮度"), isOn: $light); Toggle(t("Turn with the phone", "随手机旋转"), isOn: Binding(get: { turns != 0 }, set: { turns = $0 ? 1 : 0 })); Toggle(t("Camera", "相机"), isOn: Binding(get: { !noCamera }, set: { noCamera = !$0 })); Toggle(t("Films with the video chip", "用视频芯片解码"), isOn: Binding(get: { !noFilm }, set: { noFilm = !$0 })); Toggle(t("Older drivers", "使用旧版驱动"), isOn: $old) } header: { Text(t("The phone's parts", "手机硬件")) } footer: { Text(t("Vibration, motion sensors, flashlight and microphone work by themselves. With the older drivers there are none of these; iDroidmony takes them by itself when HarmonyOS does not get to its desktop.", "振动、运动传感器、手电筒和麦克风会自动可用。旧版驱动不含这些功能；如果HarmonyOS进不了桌面，iDroidmony会自动改用旧版驱动。")) }
        Section { Toggle(t("Install all of HarmonyOS' apps (not recommended)", "安装HarmonyOS的全部应用（不推荐）"), isOn: Binding(get: { all }, set: { all = $0; if $0 { trim = false } })); if !all { if trim { Button(t("They go at the next start. Keep them after all", "将在下次启动时移除，点按取消")) { trim = false } } else { Button(t("Remove the additional apps…", "移除多装的自带应用…"), role: .destructive) { less = true } } } } footer: { Text(t("Not recommended: with all 200 apps many more programs run in the background all the time. HarmonyOS as a whole gets slower and the phone hotter. Half of the 200 apps are left out, among them phone, messages, AppGallery, the assistant, health and games: most of them cannot work here, and installing them all takes much longer. Switched on later, the missing ones are added at the next start, without erasing anything. Switching it off removes nothing; the button below it does.", "不推荐：装满200个应用后，后台一直运行的程序会多很多，整个HarmonyOS都会变慢，手机也更烫。关闭时约有一半不安装，包括电话、信息、应用市场、语音助手、运动健康、游戏等：它们大多无法在这里使用，全部安装会慢很多。以后再打开也可以：下次启动时会补装缺少的应用，不会清除数据。关闭开关不会删除已安装的应用；要删除请用下面的按钮。")) }
        Section(t("Device", "设备")) { TextField(t("Name", "名称"), text: $name); TextField(t("Model, e.g. HBN-AL00", "型号，例如HBN-AL00"), text: $model).autocapitalization(.allCharacters); TextField(t("Serial number", "序列号"), text: $serial).autocapitalization(.allCharacters) }
        Section { Toggle(t("Tell about new versions", "有新版本时提醒"), isOn: $news) }
        Section { Button(t("Erase HarmonyOS' data (\(size(Files.taken(Files.data))))", "清除HarmonyOS数据（\(size(Files.taken(Files.data)))）"), role: .destructive) { erase = true }; Button(t("Remove HarmonyOS", "删除HarmonyOS"), role: .destructive) { remove = true } }
    }.confirmationDialog(t("Remove the additional apps with their data? What you have installed yourself stays.", "移除多装的自带应用及其数据？您自己安装的应用会保留。"), isPresented: $less, titleVisibility: .visible) { Button(t("Remove at the next start", "下次启动时移除"), role: .destructive) { trim = true } }.confirmationDialog(t("Erase all apps and data in HarmonyOS?", "清除HarmonyOS中的所有应用和数据？"), isPresented: $erase, titleVisibility: .visible) { Button(t("Erase", "清除"), role: .destructive) { s.erase() } }.confirmationDialog(t("Remove HarmonyOS with all its data?", "删除HarmonyOS及其所有数据？"), isPresented: $remove, titleVisibility: .visible) { Button(t("Remove", "删除"), role: .destructive) { s.remove() } }.modifier(Close(n: t("Settings", "设置"))) }
}

struct LogsPage: View {
    @EnvironmentObject var m: Machine; @State private var which = "machine.log"; @State private var text = ""; @State private var share = false; private let own = ["machine.log", "qemu.log", "last-machine.log", "last-qemu.log"]
    var body: some View { VStack(spacing: 0) {
        Picker("", selection: $which) { Text(t("Machine", "虚拟机")).tag("machine.log"); Text(t("Engine", "引擎")).tag("qemu.log"); Text(t("Last time", "上次")).tag("last-machine.log"); Text(t("Engine, last", "上次引擎")).tag("last-qemu.log"); if m.state != .off { Text("hilog").tag("hilog") } }.pickerStyle(.segmented).padding()
        ScrollView { Text(text.isEmpty ? t("Nothing yet", "暂无内容") : text).font(.system(size: 10, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).textSelection(.enabled) } }
        .onAppear(perform: load).onChange(of: which) { _ in load() }.toolbar { ToolbarItem(placement: .navigationBarLeading) { Button { UIPasteboard.general.string = text } label: { Image(systemName: "doc.on.doc") } } }.modifier(Close(n: t("Logs", "日志"))) }
    private func load() { text = ""; if which == "hilog" { m.run("hilog -x | tail -n 400", inside: true) { r in DispatchQueue.main.async { if which == "hilog" { text = r } } }; return }; let u = Files.logs.appendingPathComponent(which); guard let f = try? FileHandle(forReadingFrom: u) else { return }; let n = (try? f.seekToEnd()) ?? 0; try? f.seek(toOffset: n > 60000 ? n - 60000 : 0); text = String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self) }
}

struct AboutPage: View {
    var body: some View { Form {
        Section { Text("iDroidmony \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.headline); Text(t("On Android, HarmonyOS' programs run directly on the phone's own Linux kernel. iOS has none and lets no app start other programs, so here a small Linux runs in a virtual machine, and in it Droidmony's runtime with HarmonyOS. That costs speed.", "在Android上，HarmonyOS的程序直接运行在手机自己的Linux内核上。iOS没有Linux内核，也不允许应用启动其他程序，因此这里先在虚拟机里运行一个精简的Linux，再在其中用Droidmony的运行时启动HarmonyOS。代价是速度会慢一些。")).font(.subheadline) }
        Section(t("Made with", "使用的项目")) { Link("Droidmony", destination: URL(string: "https://github.com/NarYuki/Droidmony")!); Link("WindowsiOS (GPL-2.0)", destination: URL(string: "https://github.com/ammaarreshi/WindowsiOS")!); Link("Henge (GPL-2.0)", destination: URL(string: "https://github.com/Leviidev/Henge")!); Link("UTM / QEMU (GPL-2.0)", destination: URL(string: "https://github.com/utmapp/UTM/releases/tag/v5.0.3")!); Link("Linux (GPL-2.0)", destination: URL(string: "https://kernel.org")!); Link("Mesa (MIT)", destination: URL(string: "https://mesa3d.org")!) }
        Section { Text(t("Not made, endorsed or supported by HUAWEI or Apple.", "本软件与HUAWEI、Apple均无关联，也未获其认可或支持。")).font(.footnote).foregroundColor(.secondary) }
    }.modifier(Close(n: t("About", "关于"))) }
}
