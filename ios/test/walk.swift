// walk.swift: the app's pages in an iPhone simulator, one after the other, as pictures: MAIN=walk sh ios/test/show.sh OUT; they lie in /tmp/pages of the Mac
import SwiftUI
import UIKit
@main struct Try: App { @StateObject var m = Machine(); var body: some Scene { WindowGroup { Color.black.onAppear { run(m) } } } }
func run(_ m: Machine) {
    try? FileManager.default.createDirectory(atPath: "/tmp/pages", withIntermediateDirectories: true); let store = Setup()
    let l: [(String, AnyView)] = [("home", AnyView(Home())), ("settings", AnyView(SettingsPage())), ("install", AnyView(InstallPage())), ("files", AnyView(FilesPage())), ("shell", AnyView(ShellPage())), ("boxes", AnyView(BoxesPage())), ("roots", AnyView(RootsPage()))] + boots()
    func next(_ i: Int) { guard i < l.count, let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.windows.first else { print("done"); return }
        w.rootViewController = UIHostingController(rootView: l[i].1.environmentObject(m).environmentObject(store)); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { let p = UIGraphicsImageRenderer(bounds: w.bounds, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).pngData { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }; do { try p.write(to: URL(fileURLWithPath: "/tmp/pages/\(l[i].0).png")); print("page \(l[i].0)") } catch { print("page \(l[i].0): \(error)") }; next(i + 1) } }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { next(0) } }
/// The waiting page at several moments of a start.
func boots() -> [(String, AnyView)] { func page(_ n: String, _ s: String, _ f: (Boot) -> Void) -> (String, AnyView) { let b = Boot(); f(b); return (n, AnyView(ZStack { Color.black; VStack { Spacer(); Starting(words: s, again: "", boot: b, logs: {}, close: {}) }.padding(.bottom, 130) }.ignoresSafeArea())) }
    return [page("boot1", t("Preparing HarmonyOS", "正在准备HarmonyOS")) { $0.seconds = 12 }, page("boot2", "") { $0.seconds = 95; $0.programs = 143; $0.busy = 88; $0.all = 219 }, page("boot3", "") { $0.seconds = 312; $0.programs = 171; $0.busy = 93; $0.apps = 47; $0.all = 99 }, page("boot4", "") { $0.seconds = 4000; $0.programs = 61; $0.busy = 99; $0.all = 219; $0.slowly = true }, page("boot5", "") { $0.seconds = 1810; $0.programs = 90; $0.busy = 2; $0.all = 99; $0.stuck = "foundation x4" }, page("boot6", "") { $0.seconds = 700; $0.programs = 180; $0.busy = 60; $0.apps = 101; $0.all = 99; $0.desktop = true }] }
