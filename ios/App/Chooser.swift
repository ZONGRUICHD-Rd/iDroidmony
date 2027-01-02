// Choosing files. Inside LiveContainer iOS' file picker shows all files, but a tap on one does nothing: the picker is told the name of the app that is inside, while iOS knows the program by the name it has been signed with, and hands the file to nobody.
// LiveContainer has a switch for that in each app's settings (off at first); here the picker is told the right name in any case, so that nobody has to look for the switch.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class Chooser: NSObject, UIDocumentPickerDelegate {
    private static var last: Chooser?; private let done: ([URL]) -> Void
    private init(_ done: @escaping ([URL]) -> Void) { self.done = done }
    /// The name iOS knows this program by: that of its signature, without the team.
    static var signed: String? = { guard let s = Memory.rights?["application-identifier"] as? String, let dot = s.firstIndex(of: ".") else { return nil }; let n = String(s[s.index(after: dot)...]); return n.isEmpty || n.contains("*") ? nil : n }()
    /// What the picker has last been told, for the log.
    private(set) static var told = ""
    /// Only where the two names differ. The same place in iOS as LiveContainer's own remedy (TweakLoader/DocumentPicker.m); both together do no harm.
    private(set) static var mended: Bool = { guard let n = signed, n != Bundle.main.bundleIdentifier else { return false }
        dlopen("/System/Library/PrivateFrameworks/DocumentManager.framework/DocumentManager", RTLD_NOW); let s = NSSelectorFromString("setHostIdentifier:"); guard let c = NSClassFromString("DOCConfiguration"), let m = class_getInstanceMethod(c, s) else { print("files: the picker cannot be told the right name here"); return false }
        typealias Set = @convention(c) (AnyObject, Selector, NSString?) -> Void; let old = unsafeBitCast(method_getImplementation(m), to: Set.self); let new: @convention(block) (AnyObject, NSString?) -> Void = { me, x in told = "\(n), not \(x ?? "nothing")"; old(me, s, n as NSString) }
        method_setImplementation(m, imp_implementationWithBlock(new)); print("files: the picker is told the name of the signature"); return true }()

    /// `copy`: iOS puts copies into the app's own folder, also of files that lie in iCloud; else the files stay where they are.
    static func show(many: Bool, copy: Bool, _ done: @escaping ([URL]) -> Void) { present(many: many, copy: copy, tries: 10, done) }
    private static func present(many: Bool, copy: Bool, tries: Int, _ done: @escaping ([URL]) -> Void) {
        _ = mended; guard var top = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }; while let n = top.presentedViewController, !n.isBeingDismissed { top = n }
        if top.presentedViewController?.isBeingDismissed == true { guard tries > 0 else { return }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { present(many: many, copy: copy, tries: tries - 1, done) }; return }
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: copy), c = Chooser(done); p.allowsMultipleSelection = many; p.shouldShowFileExtensions = true; p.delegate = c; last = c; top.present(p, animated: true) }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { print("files: the picker was told \(Chooser.told.isEmpty ? "the usual name" : Chooser.told); \(urls.count) chosen, \(urls.filter { Files.fm.isReadableFile(atPath: $0.path) }.count) can be read"); Chooser.last = nil; done(urls) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { print("files: none chosen; the picker was told \(Chooser.told.isEmpty ? "the usual name" : Chooser.told)"); Chooser.last = nil }

    /// What was copied in the Files app (hold a file, Copy): a way that does not need the picker. Gives copies in a folder of their own.
    static func pasted(_ done: @escaping ([URL]) -> Void) { let l = UIPasteboard.general.itemProviders, g = DispatchGroup(), dir = Files.fm.temporaryDirectory.appendingPathComponent("pasted").appendingPathComponent(UUID().uuidString), lock = NSLock(); try? Files.fm.createDirectory(at: dir, withIntermediateDirectories: true); var out: [URL] = []
        for (i, p) in l.enumerated() { guard let kind = p.registeredTypeIdentifiers.first(where: { $0 != UTType.fileURL.identifier && $0 != UTType.url.identifier }) ?? p.registeredTypeIdentifiers.first else { continue }; g.enter()
            p.loadFileRepresentation(forTypeIdentifier: kind) { u, _ in defer { g.leave() }; guard let u else { return } /* it is gone when this returns */
                var n = u.lastPathComponent; if let s = p.suggestedName.map({ ($0 as NSString).lastPathComponent }), !s.isEmpty { n = Parcels.wanted(URL(fileURLWithPath: s)) || u.pathExtension.isEmpty ? s : s + "." + u.pathExtension } else if let a = (try? Signer.Zip(u)).flatMap({ try? Signer.about($0) }) { n = a.bundle + "-\(i + 1).hap" /* iOS made up a name of numbers */ }
                let to = dir.appendingPathComponent("\(i)").appendingPathComponent(n); try? Files.fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); if (try? Files.fm.copyItem(at: u, to: to)) != nil { lock.lock(); out.append(to); lock.unlock() } } }
        g.notify(queue: .main) { print("files: \(out.count) of \(l.count) pasted"); done(out) } }
    /// Opens a folder of this app in the Files app; nil where that app does not show it.
    static func place(_ u: URL) -> URL? { let p = u.resolvingSymlinksInPath().path; guard !p.contains("/AppGroup/"), let q = p.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }; return URL(string: "shareddocuments://" + q) }
}
extension View {
    func choose(_ on: Binding<Bool>, many: Bool = false, copy: Bool = false, _ done: @escaping ([URL]) -> Void) -> some View { onChange(of: on.wrappedValue) { x in guard x else { return }; on.wrappedValue = false; Chooser.show(many: many, copy: copy, done) } }
}
