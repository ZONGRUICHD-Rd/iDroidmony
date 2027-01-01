// looks.swift: one page of the app at a time, as PAGE says, for the pictures of ios/test/looks.sh.
import SwiftUI
import UIKit
@main struct Looks: App {
    @StateObject private var m = Machine(); @StateObject private var s = Setup(); private let page = ProcessInfo.processInfo.environment["PAGE"] ?? "home"
    init() {
        let p = ProcessInfo.processInfo.environment["PAGE"] ?? "home"; for n in Firmware.wanted + ["data"] { Files.remove(Files.image(n)) }; Files.remove(Files.about); Files.remove(Files.flag); UserDefaults.standard.set(false, forKey: "news"); UserDefaults.standard.set(p == "ready" || p == "expert", forKey: "jitAnyway")
        if p == "ultimate" || p == "welcome2" { Inside.kind = .ultimate } else if p == "container" || p == "guide2" { Inside.kind = .container }
        if p != "welcome", p != "welcome2", p != "fetching" { for n in Firmware.wanted { try? Data("x".utf8).write(to: Files.image(n)) }; try? "HBN-AL00 7.0.0.107".write(to: Files.about, atomically: true, encoding: .utf8) }
    }
    var body: some Scene { WindowGroup { shown.environmentObject(m).environmentObject(s).tint(blue).onAppear(perform: set) } }
    private func set() { switch page { case "fetching": s.busy = true; s.done = 0.42; s.speed = "18.2 MB/s · " + t("about 4 min left", "约剩4分钟"); case "running", "panel": m.state = .running; case "starting": m.state = .starting(t("Starting the virtual machine", "正在启动虚拟机")); case "failed": m.state = .failed("dm_create: no memory"); case "ended": m.state = .ended; default: break } }
    private func way<C: View>(_ c: C) -> some View { NavigationStack { c.environment(\.pushed, true) } }
    @ViewBuilder private var shown: some View {
        switch page {
        case "settings": way(SettingsPage()); case "expert": way(ExpertPage()); case "device": way(DevicePage()); case "storage": way(StoragePage()); case "about": way(AboutPage()); case "boxes": way(BoxesPage()); case "memory": way(MemoryPage()); case "install": way(InstallPage())
        case "apps": Color.gray.sheet(isPresented: .constant(true)) { AppsPage() }; case "guide2", "guide3": Color.gray.sheet(isPresented: .constant(true)) { GuidePage() }; case "logs": Color.gray.sheet(isPresented: .constant(true)) { LogsPage().environmentObject(m) }; case "shell": Color.gray.sheet(isPresented: .constant(true)) { ShellPage().environmentObject(m) }
        case "running", "starting", "failed", "ended": Running().ignoresSafeArea()
        case "panel": ZStack { LinearGradient(colors: [.cyan, .blue, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing); VStack(spacing: 30) { ForEach(0 ..< 9, id: \.self) { i in HStack(spacing: 30) { ForEach(0 ..< 4, id: \.self) { j in RoundedRectangle(cornerRadius: 16).fill(Color(hue: Double(i * 4 + j) / 36, saturation: 0.7, brightness: 0.95)).frame(width: 60, height: 60) } } } }; Panel(typing: .constant(false), gauge: .constant(true), close: {}, show: { _ in }, logs: {}) }.ignoresSafeArea().environment(\.colorScheme, .dark)
        default: Root() }
    }
}
