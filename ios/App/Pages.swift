// The pages that need a running HarmonyOS (installing apps, files, a shell), several HarmonyOS side by side, and the look for a newer iOSmony.
import CryptoKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum Install {
    private static var keys: URL { Files.home.appendingPathComponent("sign") }; static var authorities: URL { Files.home.appendingPathComponent("authorities") }
    /// What prepare.cc adds to the publishers HarmonyOS trusts, at each start.
    static func trust() -> String { do { return Signer.trust(try Signer.keys(keys), roots().map(\.1)) } catch { print("the key for apps: \(error)"); return "" } }
    static func roots() -> [(URL, Data)] { ((try? Files.fm.contentsOfDirectory(at: authorities, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap { u in (try? Data(contentsOf: u)).map { (u, $0) } } }
    static func add(_ u: URL) throws {
        let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }
        let d = try Data(contentsOf: u); guard d.count < 1 << 20 else { throw Trouble(t("That is no certificate.", "这不是有效的证书。")) }
        let certs = try Signer.certificates(d)
        for c in certs { guard Signer.subject(c) != nil else { throw Trouble(t("This certificate's subject cannot be read.", "无法读取此证书的主题信息。")) } }
        try Files.fm.createDirectory(at: authorities, withIntermediateDirectories: true)
        for c in certs {
            let name = String((Signer.subject(c) ?? "").filter { $0.isLetter || $0.isNumber || $0 == " " }.suffix(48))
            let tag = SHA256.hash(data: c).prefix(6).map { String(format: "%02x", $0) }.joined()
            try c.write(to: authorities.appendingPathComponent("\(tag)-\(name).der"))
        }
    }

    /// HAP and HSP files, or an .app package, which is a zip of them. HarmonyOS' own package manager installs them. Signed ones keep their signature unless `anew`.
    static func run(_ m: Machine, _ files: [URL], anew: Bool, _ say: @escaping (String, Double) -> Void) throws -> String {
        guard let phone = m.currentPhone(), m.isRunning else { throw Trouble(t("Start HarmonyOS first.", "请先启动HarmonyOS。")) }; let dir = Files.fm.temporaryDirectory.appendingPathComponent("hap"); Files.remove(dir); try Files.fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { Files.remove(dir) }; let checks = t("Checking the package", "正在检查安装包"); say(checks, 0)
        var l: [URL] = []; func clean(_ s: String) -> String { String(s.split(separator: "/").last ?? "app.hap").filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || "._-".contains($0) }.suffix(80).description }
        for u in files { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }; let z = try Signer.Zip(u); let inner = u.pathExtension.lowercased() == "app" ? z.packages : []; if u.pathExtension.lowercased() == "app" { guard !inner.isEmpty, inner.count <= 200 else { throw Trouble(t("There is no HAP in it.", "里面没有HAP文件。")) }; for n in inner { let o = dir.appendingPathComponent("\(l.count)-\(clean(n))"); try z.take(n, to: o); l.append(o) } } else { var n = clean(u.lastPathComponent); if !n.lowercased().hasSuffix(".hap"), !n.lowercased().hasSuffix(".hsp") { n += ".hap" }; let o = dir.appendingPathComponent("\(l.count)-\(n)"); try Files.fm.copyItem(at: u, to: o); l.append(o) } }
        let about = try l.map { u -> (URL, Signer.About, Bool) in let z = try Signer.Zip(u); return (u, try Signer.about(z), z.signed) }; var send: [URL] = []; let k = try Signer.keys(keys)
        for (i, (u, a, signed)) in about.enumerated() { if signed && !anew { send.append(u); continue }; let o = dir.appendingPathComponent("s" + u.lastPathComponent), all = about.filter { $0.1.bundle == a.bundle }.flatMap { $0.1.permissions }; try Signer.hap(u, o, k, permissions: all) { p in say(t("Signing", "正在签名") + " \(i + 1)/\(about.count)", p) }; Files.remove(u); send.append(o) }
        let to = "/data/local/tmp/droidmony-\(Int(Date().timeIntervalSince1970))"; for (i, u) in send.enumerated() { try phone.put(u, "\(to)/\(u.lastPathComponent)") { p in say(t("Handing it over to HarmonyOS", "正在传给HarmonyOS") + " \(i + 1)/\(send.count)", p) } }
        say(t("HarmonyOS is installing", "HarmonyOS正在安装"), 1); let done = DispatchSemaphore(value: 0); var r = ""; m.run("chmod 755 \(to); chmod 644 \(to)/*; bm install -r -p \(to); rm -rf \(to)", inside: true) { r = $0; done.signal() }; guard done.wait(timeout: .now() + 180) == .success else { throw Trouble(t("HarmonyOS does not answer.", "HarmonyOS没有回应。")) }
        guard r.lowercased().contains("success") else { throw Refused(text: r.trimmingCharacters(in: .whitespacesAndNewlines), foreign: !anew && about.contains { $0.2 }) }; return Array(Set(about.map { $0.1.bundle })).sorted().joined(separator: ", ") }
    struct Refused: Error { let text: String, foreign: Bool }
}

/// The folder "Download" that HarmonyOS' file manager shows.
struct FilesPage: View {
    private static let place = "/data/service/el2/100/hmdfs/account/files/Docs/Download"
    @EnvironmentObject var m: Machine; @State private var pick = false; @State private var busy = ""; @State private var part = 0.0; @State private var getting = false; @State private var bad = ""; @State private var files: [(String, Int64)] = []; @State private var share: Shared?
    struct Shared: Identifiable { let id = UUID(); let url: URL }
    var body: some View { Form {
        Section { Button(t("Bring files into HarmonyOS…", "导入文件到HarmonyOS…")) { pick = true }.disabled(!busy.isEmpty || m.state != .running); if !busy.isEmpty { if getting { ProgressView(busy) } else { ProgressView(busy, value: part) } }; if !bad.isEmpty { Text(bad).font(.footnote).foregroundColor(.red) } } footer: { Text(t("They lie in HarmonyOS' file manager under Downloads. Its media library may see them only after its next start.", "文件会出现在HarmonyOS文件管理的“下载”中。图库等可能要到下次启动后才能看到。")) }
        Section(t("Downloads in HarmonyOS", "HarmonyOS的下载文件夹")) { if files.isEmpty { Text(t("Empty", "空")).foregroundColor(.secondary) }; ForEach(files, id: \.0) { f in Button { get(f.0, f.1) } label: { HStack { Text(f.0).foregroundColor(.primary).lineLimit(1); Spacer(); Text(size(f.1)).font(.footnote).foregroundColor(.secondary); Image(systemName: "square.and.arrow.up") } }.disabled(!busy.isEmpty) } }
        }.choose($pick, many: true, copy: true) { put($0) }.sheet(item: $share) { s in ShareBox(url: s.url) }.onAppear(perform: list).modifier(Close(n: t("Files", "文件"))) }
    private func list() { m.run("cd '\(FilesPage.place)' && for f in *; do [ -f \"$f\" ] && echo \"$(stat -c %s \"$f\") $f\"; done", inside: true) { r in let l = r.split(separator: "\n").compactMap { x -> (String, Int64)? in let p = x.split(separator: " ", maxSplits: 1); guard p.count == 2, let n = Int64(p[0]) else { return nil }; return (String(p[1]), n) }; DispatchQueue.main.async { files = l } } }
    private func put(_ l: [URL]) { bad = ""; getting = false; busy = " "; DispatchQueue.global(qos: .userInitiated).async { do { for u in l { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() }; if u.resolvingSymlinksInPath().path.hasPrefix(Files.fm.temporaryDirectory.resolvingSymlinksInPath().path + "/") { Files.remove(u) } }; let n = u.lastPathComponent.replacingOccurrences(of: "/", with: "_"); guard let p = m.currentPhone() else { throw Trouble(t("Start HarmonyOS first.", "请先启动HarmonyOS。")) }; try p.put(u, FilesPage.place + "/" + n) { x in DispatchQueue.main.async { busy = n; part = x } } } } catch { DispatchQueue.main.async { bad = error.localizedDescription } }; DispatchQueue.main.async { busy = ""; list() } } }
    private func get(_ n: String, _ bytes: Int64) { bad = ""; getting = true; busy = n; part = 0; DispatchQueue.global(qos: .userInitiated).async { let d = Files.fm.temporaryDirectory.appendingPathComponent("out"); Files.remove(d); try? Files.fm.createDirectory(at: d, withIntermediateDirectories: true); let u = d.appendingPathComponent(n); do { guard let p = m.currentPhone() else { throw Trouble(t("Start HarmonyOS first.", "请先启动HarmonyOS。")) }; try p.get(FilesPage.place + "/" + n, u); if bytes > 0, ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) == 0 { throw Trouble(t("HarmonyOS could not read this file.", "HarmonyOS无法读取这个文件。")) }; DispatchQueue.main.async { getting = false; busy = ""; share = Shared(url: u) } } catch { DispatchQueue.main.async { getting = false; busy = ""; bad = error.localizedDescription } } } }
}
struct ShareBox: UIViewControllerRepresentable { let url: URL; func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }; func updateUIViewController(_ v: UIActivityViewController, context: Context) {} }

/// Commands as root, in HarmonyOS or beside it in the virtual machine's own Linux.
struct ShellPage: View {
    @EnvironmentObject var m: Machine; @AppStorage("beside") private var beside = false; @State private var line = ""; @State private var text = ""; @State private var busy = false; @State private var old: [String] = []; @FocusState private var on: Bool
    var body: some View { VStack(spacing: 0) {
        Picker("", selection: $beside) { Text("HarmonyOS").tag(false); Text(t("Virtual machine", "虚拟机")).tag(true) }.pickerStyle(.segmented).padding()
        ScrollViewReader { r in ScrollView { Text(text.isEmpty ? t("Commands run as root, each on its own, for two minutes at most.", "命令以root身份逐条运行，每条最长两分钟。") : text).font(.system(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).textSelection(.enabled); Color.clear.frame(height: 1).id("end") }.onChange(of: text) { _ in r.scrollTo("end", anchor: .bottom) } }
        }.lower { HStack(spacing: 12) { Menu { ForEach(old.suffix(12).reversed(), id: \.self) { o in Button(o) { line = o } } } label: { Image(systemName: "clock.arrow.circlepath") }.disabled(old.isEmpty).accessibilityLabel(t("Earlier commands", "历史命令")); TextField("#", text: $line).font(.system(.body, design: .monospaced)).textInputAutocapitalization(.never).autocorrectionDisabled().focused($on).onSubmit(go); if busy { ProgressView() } else { Button(action: go) { Image(systemName: "arrow.up.circle.fill").font(.title2) }.disabled(line.isEmpty).accessibilityLabel(t("Run", "运行")) } }.padding(.horizontal, 16).padding(.vertical, 12).glass(Capsule()).padding(.horizontal, 16).padding(.bottom, 8) }
        .onAppear { on = true }.modifier(Close(n: t("Shell", "终端"))) }
    private func go() { let c = line.trimmingCharacters(in: .whitespaces); guard !c.isEmpty, !busy else { return }; line = ""; busy = true; old.removeAll { $0 == c }; old.append(c); text += (text.isEmpty ? "" : "\n") + "# " + c + "\n"; m.run(c, inside: !beside) { r in DispatchQueue.main.async { busy = false; text = String((text + r).suffix(60000)); on = true } } }
}

/// Several HarmonyOS on the same firmware, each with apps and data of its own.
enum Boxes {
    static var all: [Int] { [0] + (UserDefaults.standard.array(forKey: "boxes") as? [Int] ?? []) }
    /// All but the first one. A real array: of a slice, which dropFirst() gives, iOS' settings want nothing to know, and end the app.
    private static func keep(_ l: [Int]) { UserDefaults.standard.set(l, forKey: "boxes") }
    static func name(_ n: Int) -> String { UserDefaults.standard.string(forKey: "box-\(n)") ?? ((kind(n) == .pc ? t("HarmonyOS for computers", "HarmonyOS电脑版") : "HarmonyOS") + (n == 0 ? "" : " \(n + 1)")) }
    /// What it is made for: that is settled when it is made, as its data fit one kind only.
    static func kind(_ n: Int) -> Kind { Kind(rawValue: UserDefaults.standard.string(forKey: "kind-\(n)") ?? "") ?? .phone }; static var kind: Kind { kind(Settings.box) }
    /// Only before its first start.
    static func make(_ n: Int, _ k: Kind) { guard !Files.has(Files.data(n)) else { return }; if k == .phone { UserDefaults.standard.removeObject(forKey: "kind-\(n)") } else { UserDefaults.standard.set(k.rawValue, forKey: "kind-\(n)") } }
    static func add(_ k: Kind) { let n = (all.max() ?? 0) + 1; keep(Array(all.dropFirst()) + [n]); make(n, k); UserDefaults.standard.set(n, forKey: "box") }
    static func rename(_ n: Int, _ s: String) { let s = s.trimmingCharacters(in: .whitespacesAndNewlines); if s.isEmpty { UserDefaults.standard.removeObject(forKey: "box-\(n)") } else { UserDefaults.standard.set(s, forKey: "box-\(n)") } }
    static func remove(_ n: Int) { Files.remove(Files.data(n)); Apps.forget(n, choice: true); UserDefaults.standard.removeObject(forKey: "installed-\(n)"); guard n > 0 else { return }; keep(all.filter { $0 != 0 && $0 != n }); UserDefaults.standard.removeObject(forKey: "box-\(n)"); UserDefaults.standard.removeObject(forKey: "kind-\(n)"); if Settings.box == n { UserDefaults.standard.set(0, forKey: "box") } }
}
struct BoxesPage: View {
    @AppStorage("box") private var box = 0; @State private var all = Boxes.all; @State private var gone: Int?; @State private var named: Int?; @State private var name = ""
    var body: some View { Form { Section { ForEach(all, id: \.self) { n in Button { box = n } label: { HStack { Image(systemName: box == n ? "checkmark.circle.fill" : "circle").foregroundColor(blue); Image(systemName: Boxes.kind(n).sign).foregroundColor(.secondary).frame(width: 30).accessibilityLabel(Boxes.kind(n).name); VStack(alignment: .leading) { Text(Boxes.name(n)).foregroundColor(.primary); Text(Files.has(Files.data(n)) ? size(Files.taken(Files.data(n))) : t("Not started yet", "尚未启动过")).font(.footnote).foregroundColor(.secondary) }; Spacer() } }.swipeActions { Button(n == 0 ? t("Erase data", "清除数据") : t("Remove", "删除"), role: .destructive) { gone = n }; Button(t("Rename", "重命名")) { name = Boxes.name(n); named = n } } }; ForEach([Kind.phone, .pc], id: \.self) { k in Button { Boxes.add(k); all = Boxes.all; box = Settings.box } label: { Label(k == .pc ? t("Another one for computers", "新建电脑版") : t("Another one for phones", "新建手机版"), systemImage: "plus") } } }
            footer: { Text(t("Those for phones share one firmware, those for computers another, which is downloaded once more. Each has its own apps, data and settings. The chosen one starts next. The first start of each takes long. Swipe one to the left to rename or remove it.", "手机版共用一份固件，电脑版共用另一份，第一次用到时需要下载。每个都有自己的应用、数据和设置。下次启动选中的那个；每个的首次启动都很久。向左滑动可以重命名或删除。")) } }
        .confirmationDialog(gone == 0 ? t("Erase all apps and data in \(Boxes.name(0))?", "清除\(Boxes.name(0))中的所有应用和数据？") : t("Remove \(gone.map(Boxes.name) ?? "") with all its apps and data?", "删除\(gone.map(Boxes.name) ?? "")及其所有应用和数据？"), isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible, presenting: gone) { n in Button(n == 0 ? t("Erase data", "清除数据") : t("Remove", "删除"), role: .destructive) { Boxes.remove(n); all = Boxes.all; box = Settings.box } }
        .alert(t("Name", "名称"), isPresented: Binding(get: { named != nil }, set: { if !$0 { named = nil } }), presenting: named) { n in TextField("", text: $name); Button(t("Done", "完成")) { Boxes.rename(n, name); all = []; all = Boxes.all }; Button(t("Cancel", "取消"), role: .cancel) {} }.modifier(Close(n: t("Several HarmonyOS", "多个HarmonyOS"))) }
}

/// Certificates whose apps HarmonyOS takes, too.
struct RootsPage: View {
    @State private var l = Install.roots(); @State private var pick = false; @State private var bad = ""
    var body: some View { Form { Section { ForEach(l, id: \.0) { r in Text(Signer.subject(r.1) ?? r.0.lastPathComponent).font(.footnote) }.onDelete { i in for k in i { Files.remove(l[k].0) }; l = Install.roots() }; Button(t("Add a certificate…", "添加证书…")) { pick = true }; if !bad.isEmpty { Text(bad).font(.footnote).foregroundColor(.red) } } footer: { Text(t("Root certificates of publishers whose apps HarmonyOS is to take besides those of its own list. Only add what you trust. Counts from the next start; swipe to remove.", "除系统自带名单外，HarmonyOS还应接受哪些发布者签名的应用。请只添加你信任的根证书。下次启动时生效，向左滑动可删除。")) } }
        .choose($pick, copy: true) { r in if let u = r.first { do { try Install.add(u); bad = "" } catch { bad = error.localizedDescription }; l = Install.roots() } }.modifier(Close(n: t("Trusted publishers", "信任的发布者"))) }
}

/// Whether there is a newer iOSmony. GitHub is asked once a day at most, with nothing but the question; formal releases only.
enum News {
    static let page = URL(string: "https://github.com/ZONGRUICHD-Rd/iOSmony/releases/latest")!
    static func look(_ found: @escaping (String) -> Void) {
        let d = UserDefaults.standard, own = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"; func tell(_ v: String) { if newer(v, own) { DispatchQueue.main.async { found(v) } } }; if d.object(forKey: "news") != nil, !d.bool(forKey: "news") { return }; if let v = d.string(forKey: "newest") { tell(v) }; guard Date().timeIntervalSince1970 - d.double(forKey: "asked") > 86400 else { return }
        var q = URLRequest(url: URL(string: "https://api.github.com/repos/ZONGRUICHD-Rd/iOSmony/releases/latest")!); q.timeoutInterval = 15; q.setValue("iOSmony", forHTTPHeaderField: "User-Agent"); URLSession(configuration: .ephemeral).dataTask(with: q) { b, _, _ in guard let b, let j = try? JSONSerialization.jsonObject(with: b) as? [String: Any], let v = j["tag_name"] as? String, v.count < 30 else { return }; d.set(Date().timeIntervalSince1970, forKey: "asked"); d.set(v, forKey: "newest"); tell(v) }.resume() }
    static func newer(_ a: String, _ b: String) -> Bool { func n(_ s: String) -> [Int] { let s = s.hasPrefix("v") ? String(s.dropFirst()) : s; return (s.split(separator: "-").first ?? "").split(separator: ".").map { Int($0) ?? 0 } }; let x = n(a), y = n(b); for i in 0 ..< max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }; return b.contains("-") && !a.contains("-") }
}
/// How it runs, over the picture.
struct Gauge: View {
    @EnvironmentObject var m: Machine; @State private var line = ""; @State private var last: UInt64 = 0
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View { VStack { HStack { if !line.isEmpty { Text(line).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundColor(.white).padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.55)).clipShape(Capsule()) }; Spacer() }.padding(.leading, m.lies ? max(16, Turner.hole + 8) : 16).padding(.top, m.lies ? 14 : 58); Spacer() }.allowsHitTesting(false)
        .onAppear { last = m.screen.number }
        .onReceive(tick) { _ in let n = m.screen.number, f = n >= last ? n - last : 0; last = n; let h = ["", t(" · warm", " · 偏热"), t(" · hot", " · 过热降频"), t(" · too hot", " · 严重过热")][min(3, ProcessInfo.processInfo.thermalState.rawValue)]; line = "\(f) fps · \(Memory.now.taken) MB\(h)" } }
}
