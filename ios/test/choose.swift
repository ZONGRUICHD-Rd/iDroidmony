// choose.swift: the page that installs apps, for ios/test/choose.sh, whose taps choose a file. HOSTED: the app says another name than the one it was signed with, as inside LiveContainer; PLAIN: without Chooser's remedy.
import SwiftUI
import UIKit
extension Bundle { @objc var otherName: String? { self == Bundle.main ? "moe.n4tsu.inside" : self.otherName } }
@main struct Try: App { @StateObject var m = Machine(); @ObservedObject var p = Parcels.it
    init() { let e = ProcessInfo.processInfo.environment, real = Bundle.main.bundleIdentifier!, docs = Files.logs.deletingLastPathComponent(); for u in (try? Files.fm.contentsOfDirectory(at: Parcels.folder, includingPropertiesForKeys: nil)) ?? [] { Files.remove(u) }
        try? Files.fm.copyItem(at: Bundle.main.url(forResource: "probe", withExtension: "hap")!, to: docs.appendingPathComponent("probe.hap"))
        if e["HOSTED"] != nil { method_exchangeImplementations(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.bundleIdentifier))!, class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.otherName))!); Chooser.signed = e["PLAIN"] == nil ? real : nil }
        if e["PASTE"] != nil { UIPasteboard.general.itemProviders = [NSItemProvider(contentsOf: docs.appendingPathComponent("probe.hap"))!] } }
    var body: some Scene { WindowGroup { VStack { Text("name \(Bundle.main.bundleIdentifier ?? "?") waiting \(p.items.map { "\($0.name) \($0.bytes)" }.joined(separator: ",")) told [\(Chooser.told)]").accessibilityIdentifier("state").font(.caption2); InstallPage().environmentObject(m) } } } }
