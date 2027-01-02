// Apps on their way into HarmonyOS. They are chosen at any time, also before HarmonyOS runs, opened from the Files app, or simply put into iOSmony's folder "HAP" there; they wait in that folder and are installed as soon as HarmonyOS' desktop is up.
import SwiftUI

final class Parcels: ObservableObject {
    static let it = Parcels()
    struct Item: Identifiable, Equatable { let name: String, bytes: Int64; var no: String?; var id: String { name } }
    /// What waits; `no`: why HarmonyOS did not take it.
    @Published var items: [Item] = []; @Published var step = ""; @Published var part = 0.0; @Published var good = ""; @Published var trouble = ""; @Published var busy = false
    /// For a few seconds over HarmonyOS' picture.
    @Published var note = ""; private var notes = 0
    static let folder: URL = { let u = Files.logs.deletingLastPathComponent().appendingPathComponent("HAP"); try? Files.fm.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    private let worker = DispatchQueue(label: "parcels", qos: .userInitiated); private var ready = "", active = 0
    private func begin() { active += 1; busy = true }
    private func end() { active = max(0, active - 1); busy = active > 0; if !busy { step = "" } }

    private static let refusedLock = NSLock()
    private static func refusedMap() -> [String: String] { refusedLock.lock(); defer { refusedLock.unlock() }; return UserDefaults.standard.dictionary(forKey: "refused") as? [String: String] ?? [:] }
    private static func setRefused(_ k: String, _ v: String?) { refusedLock.lock(); defer { refusedLock.unlock() }; var d = UserDefaults.standard.dictionary(forKey: "refused") as? [String: String] ?? [:]; d[k] = v; UserDefaults.standard.set(d, forKey: "refused") }
    private static func clearRefused() { refusedLock.lock(); defer { refusedLock.unlock() }; UserDefaults.standard.set([String: String](), forKey: "refused") }
    static func wanted(_ u: URL) -> Bool { ["hap", "hsp", "app"].contains(u.pathExtension.lowercased()) }
    static func all() -> [Item] { let no = refusedMap(); return ((try? Files.fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])) ?? []).filter { u in wanted(u) && ((try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false) }.map { u in Item(name: u.lastPathComponent, bytes: Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0), no: no[u.lastPathComponent]) }.sorted { $0.name < $1.name } }
    /// What is in it counts, not only its name: browsers like to call a HAP ".zip". The name it gets here, or nil: no app.
    static func name(_ u: URL) -> String? { if wanted(u) { return u.lastPathComponent }; guard let z = try? Signer.Zip(u) else { return nil }; if (try? Signer.about(z)) != nil { return u.deletingPathExtension().lastPathComponent.replacingOccurrences(of: ".hap", with: "") + ".hap" }; return z.packages.isEmpty ? nil : u.deletingPathExtension().lastPathComponent + ".app" }
    /// Of a folder: the packages in it.
    private static func inside(_ u: URL) -> [URL] { var d: ObjCBool = false; guard Files.fm.fileExists(atPath: u.path, isDirectory: &d), d.boolValue else { return [u] }; return ((try? Files.fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).filter(wanted) }
    func look() { let l = Parcels.all(); if l != items { items = l } }

    /// Takes copies, and installs them if HarmonyOS runs.
    func add(_ l: [URL], _ m: Machine) { trouble = ""; good = ""; begin(); step = t("Copying", "正在复制"); part = 0
        worker.async { var bad: [String] = []
            for (i, u) in l.enumerated() { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }; let p = Double(i) / Double(l.count); DispatchQueue.main.async { self.part = p }
                let own = Parcels.inside(u); if own.isEmpty { bad.append(u.lastPathComponent + t(": there is no HAP, HSP or APP file in this folder.", "：这个文件夹里没有HAP、HSP或APP文件。")) }
                for u in own { guard Files.fm.isReadableFile(atPath: u.path) else { bad.append(u.lastPathComponent + t(": iOS does not let the app read this file. Hold it in the Files app, tap Copy, then “Paste” here.", "：iOS不允许读取这个文件。请在“文件”App里长按它，选“拷贝”，再回到这里点“粘贴”。")); continue }
                    guard let n = Parcels.name(u) else { bad.append(u.lastPathComponent + t(": that is no HAP, HSP or APP file.", "：不是HAP、HSP或APP文件。")); continue }
                    let to = Parcels.folder.appendingPathComponent(n); if u.resolvingSymlinksInPath() == to.resolvingSymlinksInPath() { continue }
                    do { let half = Parcels.folder.appendingPathComponent("." + UUID().uuidString); defer { Files.remove(half) }; try Files.fm.copyItem(at: u, to: half); Files.remove(to); try Files.fm.moveItem(at: half, to: to); Parcels.setRefused(n, nil); if u.resolvingSymlinksInPath().path.hasPrefix(Files.fm.temporaryDirectory.resolvingSymlinksInPath().path + "/") { Files.remove(u) } /* iOS' own copy for us */ } catch { bad.append(u.lastPathComponent + ": " + error.localizedDescription) } } }
            DispatchQueue.main.async { self.end(); if !bad.isEmpty { self.trouble = bad.joined(separator: "\n") }; self.look(); self.deliver(m) } } }
    func remove(_ i: Item) { guard !busy else { return }; Files.remove(Parcels.folder.appendingPathComponent(i.name)); Parcels.setRefused(i.name, nil); look() }
    /// Those that HarmonyOS has refused, once more; `anew`: signed on this phone first.
    func again(_ m: Machine, anew: Bool) { guard !busy else { return }; Parcels.clearRefused(); look(); deliver(m, anew: anew) }

    /// The files of one app belong together: HarmonyOS wants them at once.
    static func sorted(_ l: [URL]) -> [(String, [URL])] { var d: [String: [URL]] = [:], order: [String] = []; for u in l { var k = "/" + u.lastPathComponent; if u.pathExtension.lowercased() != "app", let z = try? Signer.Zip(u), let a = try? Signer.about(z), !a.bundle.isEmpty { k = a.bundle }; if d[k] == nil { order.append(k) }; d[k, default: []].append(u) }; return order.map { ($0, d[$0]!) } }
    func deliver(_ m: Machine, anew: Bool = false) { look(); guard m.state == .running, !busy, items.contains(where: { $0.no == nil }) else { return }; begin(); good = ""; let names = items.filter { $0.no == nil }.map(\.name)
        worker.async { var done: [String] = []; defer { DispatchQueue.main.async { self.end(); self.look() } }
            func say(_ s: String, _ p: Double) { DispatchQueue.main.async { self.step = s; self.part = p } }
            // The desktop's first picture comes before the last services are there
            say(t("Waiting for HarmonyOS", "正在等待HarmonyOS"), 0); guard Parcels.answers(m) else { DispatchQueue.main.async { self.trouble = t("HarmonyOS does not answer yet. The files stay here and are installed at the next chance.", "HarmonyOS还没有回应。文件会留在这里，下次有机会时自动安装。") }; return }
            for (name, l) in Parcels.sorted(names.map { Parcels.folder.appendingPathComponent($0) }) { var why: String?
                self.tell(t("Installing \(name.replacingOccurrences(of: "/", with: ""))", "正在安装\(name.replacingOccurrences(of: "/", with: ""))"))
                do { var n = ""; do { n = try Install.run(m, l, anew: anew, say) } catch let e as Install.Refused where e.foreign { n = try Install.run(m, l, anew: true, say) } /* signed for somebody else's phone: with this phone's key it may go */; done += n.components(separatedBy: ", ")
                    let k = "installed-\(Settings.box)"; UserDefaults.standard.set(Array(Set((UserDefaults.standard.stringArray(forKey: k) ?? []) + n.components(separatedBy: ", "))).sorted(), forKey: k); for u in l { Files.remove(u) } }
                catch let e as Install.Refused { why = e.text.isEmpty ? "?" : e.text } catch { why = error.localizedDescription }
                if !m.isRunning { return } // switched off in the middle: next time
                if let why { for u in l { Parcels.setRefused(u.lastPathComponent, why) }; self.tell(t("Not installed: \(name.replacingOccurrences(of: "/", with: "")). Why: menu, Install apps", "未能安装\(name.replacingOccurrences(of: "/", with: ""))，原因见菜单“安装HAP应用”")) }
                DispatchQueue.main.async { self.look() } }
            if !done.isEmpty { let n = done.joined(separator: ", "); DispatchQueue.main.async { self.good = n }; self.tell(t("Installed: \(n)", "已安装：\(n)")) } } }
    private static func answers(_ m: Machine) -> Bool { for _ in 0..<40 { guard m.isRunning else { return false }; let s = DispatchSemaphore(value: 0); var r = ""; m.run("bm dump -a | head -n 4", inside: true) { r = $0; s.signal() }; if s.wait(timeout: .now() + 20) == .success, r.contains("com.") { return true }; Thread.sleep(forTimeInterval: 3) }; return false }
    private func tell(_ s: String) { DispatchQueue.main.async { self.notes += 1; let k = self.notes; withAnimation { self.note = s }; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if k == self.notes { withAnimation { self.note = "" } } } } }
}

struct InstallPage: View {
    @EnvironmentObject var m: Machine; @ObservedObject private var p = Parcels.it; @State private var pick = false; @State private var apps: [String] = []; @State private var gone: String?
    var body: some View { Form {
        Section { Button { pick = true } label: { Label(t("Choose HAP or APP files…", "选择HAP或APP文件…"), systemImage: "plus.app").font(.headline) }.disabled(p.busy)
            Button { Chooser.pasted { l in if l.isEmpty { p.trouble = t("There is no file to paste. In the Files app hold the HAP file and tap Copy, then come back.", "没有可以粘贴的文件。请先在“文件”App里长按HAP文件，选“拷贝”，再回到这里。") } else { p.add(l, m) } } } label: { Label(t("Paste a copied file", "粘贴已拷贝的文件"), systemImage: "doc.on.clipboard") }.disabled(p.busy)
            if let u = Chooser.place(Parcels.folder) { Button { UIApplication.shared.open(u) } label: { Label(t("Open the HAP folder in Files", "在“文件”App中打开HAP文件夹"), systemImage: "folder") } }
            if p.busy { ProgressView(p.step, value: p.part) }; if !p.good.isEmpty { Label(t("Installed: ", "已安装：") + p.good, systemImage: "checkmark.circle.fill").foregroundColor(.green).font(.subheadline) }; if !p.trouble.isEmpty { Text(p.trouble).font(.footnote).foregroundColor(.red).textSelection(.enabled) } }
            footer: { Text(m.state == .running ? t("HarmonyOS runs: what you choose is installed right away and then appears on its desktop.", "HarmonyOS正在运行：选好后会立即安装，完成后出现在桌面上。") : t("HarmonyOS does not have to run: what you choose waits here and is installed by itself once the desktop is up.", "现在不需要先启动HarmonyOS：选好的应用会在这里排队，进入桌面后自动安装。")) }
        if !p.items.isEmpty { Section(t("Waiting", "等待安装")) { ForEach(p.items) { i in VStack(alignment: .leading, spacing: 4) { HStack { Text(i.name).font(.subheadline).lineLimit(1); Spacer(); Text(size(i.bytes)).font(.footnote).foregroundColor(.secondary); Button { p.remove(i) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundColor(.red).disabled(p.busy) }; if let no = i.no { Text(t("HarmonyOS does not take it: ", "HarmonyOS拒绝安装：") + no).font(.caption).foregroundColor(.red).textSelection(.enabled) } } }
            if p.items.contains(where: { $0.no != nil }) { Button(t("Sign anew and try again", "重新签名后再试")) { p.again(m, anew: true) }.disabled(p.busy || m.state != .running) } } }
        Section(t("Installed by you", "自行安装的应用")) { if apps.isEmpty { Text(t("None", "无")).foregroundColor(.secondary) }; ForEach(apps, id: \.self) { a in HStack { Text(a).font(.subheadline); Spacer(); Button(t("Remove", "卸载"), role: .destructive) { gone = a }.buttonStyle(.borderless).disabled(m.state != .running) } } }
        Section { } footer: { Text(t("Only HarmonyOS apps (HAP, HSP, APP) go here, not Android's APK. If the choice of files does not work: hold the file in the Files app, tap Copy, and paste it here; or put it into the HAP folder. Packages nobody has signed, or signed for another device, are signed on this phone with a key that only it has. Apps that need HUAWEI's services may not run.", "只支持鸿蒙应用（HAP、HSP、APP），不支持安卓APK。如果选择文件不成功：在“文件”App里长按文件，选“拷贝”，再回到这里粘贴；或者直接放进HAP文件夹。没有签名、或为其他设备签名的安装包，会用本机独有的密钥在手机上重新签名。依赖华为服务的应用可能无法运行。")) }
        }.choose($pick, many: true, copy: true) { p.add($0, m) }.confirmationDialog(t("Remove \(gone ?? "") with its data?", "卸载\(gone ?? "")并删除其数据？"), isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible) { Button(t("Remove", "卸载"), role: .destructive) { if let a = gone { m.run("bm uninstall -n \(a)", inside: true) { _ in DispatchQueue.main.async { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "installed-\(Settings.box)") ?? []).filter { $0 != a }, forKey: "installed-\(Settings.box)"); list() } } } } }
        .onAppear { list(); p.look() }.onChange(of: p.good) { _ in list() }.modifier(Close(n: t("Install apps (HAP)", "安装HAP应用"))) }
    private func list() { apps = UserDefaults.standard.stringArray(forKey: "installed-\(Settings.box)") ?? [] }
}
