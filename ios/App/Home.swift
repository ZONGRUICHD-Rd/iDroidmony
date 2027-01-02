// The start page: getting HarmonyOS, starting it, and the way to everything else.
import SwiftUI
import UIKit

struct Home: View {
    @EnvironmentObject var m: Machine; @EnvironmentObject var s: Setup; @State private var pick = false; @State private var ask = false; @State private var address = ""; @State private var apps = false; @State private var crashed = Files.has(Files.flag) && Files.before != "rest"; @State private var jit = Engine.jit; @State private var missing = false; @State private var slowly = false; @State private var soon = false; @State private var tries = 0; @State private var guide = false; @State private var newer = ""; @ObservedObject private var parcels = Parcels.it; @State private var kind = Boxes.kind; @AppStorage("box") private var box = 0; @AppStorage("noJit") private var noJit = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    enum Page: Hashable { case install, settings, memory, logs, about, boxes, roots }
    private var offer: Offer { Firmware.offer(kind) }
    private var ready: Bool { jit && !noJit }
    /// The same for who looks at it: LiveContainer-Ultimate switches JIT on by itself after the tap.
    private var able: Bool { ready || !jit && !noJit && Inside.kind == .ultimate }
    var body: some View {
        NavigationStack {
            List {
                notices
                if s.busy { fetching } else if s.installed { machine } else { welcome }
                Section(t("Apps", "应用")) {
                    NavigationLink(value: Page.install) { Entry("plus.app.fill", .blue, t("Install apps (HAP)", "安装HAP应用"), parcels.items.isEmpty ? "" : t("\(parcels.items.count) waiting", "\(parcels.items.count)个等待安装")) }
                    Button { apps = true } label: { HStack { Entry("square.grid.2x2.fill", .indigo, t("Preinstalled apps", "选择预装应用")); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundColor(Color(.tertiaryLabel)) } }
                }
                Section {
                    NavigationLink(value: Page.boxes) { Entry("square.stack.3d.up.fill", .teal, t("Several HarmonyOS", "多个HarmonyOS"), Boxes.name(box)) }
                    if Inside.kind != .ultimate { NavigationLink(value: Page.memory) { Entry("memorychip.fill", .green, t("More memory", "更多内存")) } } // LiveContainer-Ultimate asks Apple for it by itself
                    NavigationLink(value: Page.roots) { Entry("checkmark.seal.fill", .orange, t("Trusted publishers", "信任的发布者")) }
                } header: { Text(t("System", "系统")) }
                Section(t("Help", "帮助")) { NavigationLink(value: Page.logs) { Entry("doc.text.fill", .gray, t("Logs", "日志")) }; NavigationLink(value: Page.about) { Entry("info.circle.fill", .gray, t("About", "关于")) } }
            }
            .listStyle(.insetGrouped).navigationTitle("iOSmony").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { NavigationLink(value: Page.settings) { Label(t("Settings", "设置"), systemImage: "gearshape") } } }
            .lower { lower }
            .navigationDestination(for: Page.self) { p in Group { switch p { case .install: InstallPage(); case .settings: SettingsPage(); case .memory: MemoryPage(); case .logs: LogsPage(); case .about: AboutPage(); case .boxes: BoxesPage(); case .roots: RootsPage() } }.environment(\.pushed, true) }
        }
        .choose($pick) { l in if let u = l.first { s.take { try FileSource(u) } } }
        .alert(t("Address of a full package", "完整固件包的网址"), isPresented: $ask) { TextField("https://update.dbankcdn.com/…", text: $address); Button(t("Download", "下载")) { let a = address; s.take { NetSource(try NetSource.clean(a)) } }; Button(t("Cancel", "取消"), role: .cancel) {} }
        .onReceive(tick) { _ in if soon, ready, s.installed, !s.busy { soon = false; start() }; if jit != Engine.jit { jit.toggle() } } // the debugger comes when the app is already open; a second later it is at work, and what was asked for begins
        .onAppear { parcels.look(); News.look { newer = $0 }; if UserDefaults.standard.bool(forKey: "startNow"), s.installed { m.start(UIScreen.main.bounds.size, plain: true) } } // for ios/tools/start.sh
        .onChange(of: box) { _ in soon = false; kind = Boxes.kind; s.look() }.onChange(of: kind) { k in if k != Boxes.kind { Boxes.make(box, k); kind = Boxes.kind; s.look() } }.onChange(of: s.installed) { if !$0 { soon = false } }
        .sheet(isPresented: $apps) { AppsPage() }.sheet(isPresented: $guide) { GuidePage() }
    }

    @ViewBuilder private var notices: some View {
        if Inside.windowed { Section { Label(t("This is a multitasking window of LiveContainer. HarmonyOS hangs here: close it and open iOSmony by itself.", "现在是LiveContainer的多任务窗口，HarmonyOS在这里会卡死。请关闭后单独打开iOSmony。"), systemImage: "macwindow.badge.plus").font(.subheadline).foregroundColor(.orange) } }
        if crashed { Section { VStack(alignment: .leading, spacing: 6) { Label(t("The last run ended unexpectedly", "上次运行意外结束"), systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundColor(.orange); Text(LastRun.it.words).font(.subheadline).foregroundColor(.secondary); Text(LastRun.it.numbers).font(.caption.monospacedDigit()).foregroundColor(.secondary) }.padding(.vertical, 4); NavigationLink(t("Show the logs", "查看日志"), value: Page.logs) } }
        if !newer.isEmpty { Section { Link(destination: News.page) { Entry("arrow.down.circle.fill", .blue, t("iOSmony \(newer) is out", "iOSmony \(newer)已发布"), t("Look", "查看")) } } }
        if let e = s.trouble { Section { Label(e, systemImage: "xmark.octagon.fill").foregroundColor(.red).font(.subheadline) } }
    }

    /// Nothing is here yet: what it is, and what it takes.
    private var welcome: some View { Section {
        Head(name: t("Welcome to iOSmony", "欢迎使用iOSmony"), words: t("HarmonyOS 7, in an app on your iPhone.", "在iPhone上的一个应用里运行HarmonyOS 7。")) {}
        Picker(t("Kind", "版本"), selection: $kind) { ForEach([Kind.phone, .pc], id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
        if kind == .pc { point("laptopcomputer", t("The desktop of a computer", "电脑桌面"), t("With windows, lying on its side, and a computer's keyboard on the screen. New, and needs more of the phone than the one for phones.", "横屏显示，应用在窗口里运行，屏幕上可以调出电脑键盘。这是新功能，比手机版更占性能。")) }
        point("arrow.down.circle", t("Straight from HUAWEI", "直接从华为下载"), t("iOSmony contains nothing of HUAWEI's. The firmware of the \(offer.name) (\(offer.version)) comes from HUAWEI's own server.", "iOSmony不含HUAWEI的任何文件，\(offer.name)的固件（\(offer.version)）由华为服务器提供。"))
        point("internaldrive", t("\(size(offer.room)) of room", "需要\(size(offer.room))空间"), t("\(size(offer.size)) are downloaded, best over Wi-Fi.", "下载量为\(size(offer.size))，建议使用Wi-Fi。") + (offer.left < offer.room ? t(" About \(size(offer.left)) stay taken.", "完成后占用约\(size(offer.left))。") : ""))
        point("iphone", t("Keep the app open", "下载时保持打开"), t("iOS stops the download in the background.", "切到后台时，iOS会中断下载。"))
        if Inside.kind == .ultimate { point("network", t("Needs LocalDevVPN", "需要LocalDevVPN"), t("Connect it before HarmonyOS starts. LiveContainer does the rest.", "启动HarmonyOS前先连接它，其余的由LiveContainer完成。")) }
        if Inside.kind == .alone { HStack(alignment: .top, spacing: 16) { Image(systemName: "star.circle").font(.title2).foregroundColor(blue).frame(width: 34).accessibilityHidden(true); VStack(alignment: .leading, spacing: 2) { Text(t("Best inside LiveContainer-Ultimate", "建议在LiveContainer-Ultimate里使用")).font(.subheadline.bold()); Text(t("It can switch JIT on by itself, which HarmonyOS needs. Change before the download: each place keeps its own files.", "它自带启用JIT的功能，而HarmonyOS离不开JIT。请在下载前换过去，两边的文件不互通。")).font(.subheadline).foregroundColor(.secondary); Link(t("Get it", "前往下载"), destination: Inside.home).font(.subheadline) } } }
    }.listRowBackground(Color.clear).listRowSeparator(.hidden) }
    private func point(_ sign: String, _ a: String, _ b: String) -> some View { HStack(alignment: .top, spacing: 16) { Image(systemName: sign).font(.title2).foregroundColor(blue).frame(width: 34).accessibilityHidden(true); VStack(alignment: .leading, spacing: 2) { Text(a).font(.subheadline.bold()); Text(b).font(.subheadline).foregroundColor(.secondary) } } }

    private var fetching: some View { Section {
        Head(name: t("Fetching HarmonyOS", "正在获取HarmonyOS"), words: t("Keep iOSmony open: iOS stops the download in the background.", "请保持iOSmony在前台：切到后台时iOS会中断下载。")) { VStack(spacing: 8) { ProgressView(value: s.done); HStack { Text("\(Int(s.done * 100)) %"); Spacer(); Text(s.speed) }.font(.footnote.monospacedDigit()).foregroundColor(.secondary) }.padding(.top, 8) }
    } }

    /// HarmonyOS is here.
    private var machine: some View { Section {
        Head(name: Boxes.name(box), words: s.about) { HStack(spacing: 6) { Image(systemName: able ? "checkmark.circle.fill" : "bolt.slash.fill").accessibilityHidden(true); Text(able ? t("Ready to start", "可以启动") : noJit && jit ? t("JIT is switched off in the settings", "JIT已在设置中关闭") : t("JIT is not on yet", "尚未启用JIT")) }.font(.subheadline.weight(.medium)).foregroundColor(able ? .green : .orange).padding(.top, 2) }.listRowSeparator(.hidden)
        if !jit { if Inside.kind != .ultimate { Button { guide = true } label: { HStack { Text(t("How to switch JIT on", "怎样启用JIT")); Spacer(); Image(systemName: "questionmark.circle") } } }
            if missing { Text(Inside.kind == .ultimate ? t("That did not work. Make sure that LocalDevVPN is connected and try again. If it still fails, look at Settings › Performance & JIT in LiveContainer.", "没有成功。请确认LocalDevVPN已连接，然后重试。仍然不行时，到LiveContainer的“设置 › 性能与JIT中心”检查。") : t("That did not work: StikDebug is not installed, or could not switch JIT on.", "没有成功：未安装StikDebug，或StikDebug未能启用JIT。")).font(.footnote).foregroundColor(.red) } }
    } footer: {
        if !jit { switch Inside.kind {
            case .ultimate: Text(soon ? t("Getting ready. HarmonyOS starts by itself after that.", "正在准备，完成后HarmonyOS会自动启动。") : t("Connect LocalDevVPN, then tap the button: HarmonyOS starts by itself.", "先连接LocalDevVPN，再点下面的按钮，HarmonyOS会自动启动。"))
            case .container: Text(t("Without JIT HarmonyOS is far too slow to use. In this LiveContainer it has to be switched on before iOSmony is opened.", "没有JIT时，HarmonyOS慢到无法使用。在这个版本的LiveContainer里，要先启用JIT，再打开iOSmony。"))
            case .alone: Text(t("Without JIT HarmonyOS is far too slow to use. StikDebug switches it on and opens iOSmony again; then tap Start.", "没有JIT时，HarmonyOS慢到无法使用。StikDebug可以启用JIT，随后会重新打开iOSmony，这时再点“启动”。")) } }
        else if !Files.has(Files.data(box)) { Text(t("Before the first start you can choose below which apps HarmonyOS installs.", "首次启动前，可以先在下面选好要预装哪些应用。")) }
        else { Text(t("The app may stand still for a minute after the tap, while the memory is prepared.", "点“启动”后，应用可能会停住一分钟左右，这是在准备内存。")) }
    } }

    /// The one thing to do next, always in reach of the thumb.
    private var lower: some View { VStack(spacing: 10) {
        if s.busy { Button { s.stop() } label: { wide(t("Cancel", "取消")) }.glassy() }
        else if !s.installed {
            Button { s.take { NetSource(try NetSource.clean(offer.address)) } } label: { wide(t("Download HarmonyOS", "下载HarmonyOS")) }.glassy(true)
            Menu(t("Other ways", "其他方式")) { Button { pick = true } label: { Label(t("From a file…", "从文件导入…"), systemImage: "folder") }; Button { ask = true } label: { Label(t("From an address…", "从网址下载…"), systemImage: "link") } }.font(.subheadline)
        } else if ready { Button { start() } label: { wide(t("Start", "启动"), "play.fill") }.glassy(true) }
        else {
            if jit { Button { UserDefaults.standard.set(false, forKey: "noJit"); start() } label: { wide(t("Use JIT and start", "使用JIT启动"), "bolt.fill") }.glassy(true) } else { switch Inside.kind {
                case .ultimate: Button(action: ask4jit) { if soon { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 5) } else if noJit { wide(t("Switch JIT on and start", "启用JIT并启动"), "bolt.fill") } else { wide(t("Start", "启动"), "play.fill") } }.glassy(true).disabled(soon)
                case .container: Button { guide = true } label: { wide(t("How to switch JIT on", "怎样启用JIT"), "bolt.fill") }.glassy(true)
                case .alone: Button(action: ask4jit) { wide(t("Switch JIT on with StikDebug", "用StikDebug启用JIT"), "bolt.fill") }.glassy(true) } }
            if able { } else { Button(t("Start without JIT…", "不用JIT启动…")) { slowly = true }.font(.subheadline)
                .confirmationDialog(t("Without JIT HarmonyOS takes hours to start, or never gets to its desktop.", "没有JIT时，HarmonyOS要几个小时才能启动，也可能一直进不了桌面。"), isPresented: $slowly, titleVisibility: .visible) { Button(t("Start without JIT", "不用JIT，仍然启动"), role: .destructive) { start(plain: true) }; Button(t("Cancel", "取消"), role: .cancel) {} } }
        } }.controlSize(.large).frame(maxWidth: 480).padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 10).frame(maxWidth: .infinity) }
    private func wide(_ n: String, _ sign: String? = nil) -> some View { HStack(spacing: 8) { if let sign { Image(systemName: sign) }; Text(n) }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }
    private func start(plain: Bool = false) { crashed = false; m.start(UIScreen.main.bounds.size, plain: plain) }
    private func ask4jit() { missing = false; guard let u = Engine.ask else { return }; if Inside.kind == .ultimate { soon = true; tries += 1; UserDefaults.standard.set(false, forKey: "noJit"); let mine = tries; DispatchQueue.main.asyncAfter(deadline: .now() + 90) { if soon, tries == mine { soon = false; missing = true } } }; UIApplication.shared.open(u, options: [:]) { ok in if !ok { soon = false; missing = true } } }
}
