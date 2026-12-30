// walk.swift: the app's pages in an iPhone simulator, one after the other, as pictures: MAIN=walk sh ios/test/show.sh OUT; they lie in /tmp/pages of the Mac
import SwiftUI
import UIKit
@main struct Try: App { @StateObject var m = Machine(); var body: some Scene { WindowGroup { Color.black.onAppear { run(m) } } } }
func run(_ m: Machine) {
    try? FileManager.default.createDirectory(atPath: "/tmp/pages", withIntermediateDirectories: true); let store = Setup()
    let l: [(String, AnyView)] = [("home", AnyView(Home())), ("settings", AnyView(SettingsPage())), ("install", AnyView(InstallPage())), ("files", AnyView(FilesPage())), ("shell", AnyView(ShellPage())), ("boxes", AnyView(BoxesPage())), ("roots", AnyView(RootsPage()))]
    func next(_ i: Int) { guard i < l.count, let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.windows.first else { print("done"); return }
        w.rootViewController = UIHostingController(rootView: l[i].1.environmentObject(m).environmentObject(store)); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { let p = UIGraphicsImageRenderer(bounds: w.bounds, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).pngData { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }; do { try p.write(to: URL(fileURLWithPath: "/tmp/pages/\(l[i].0).png")); print("page \(l[i].0)") } catch { print("page \(l[i].0): \(error)") }; next(i + 1) } }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { next(0) } }
