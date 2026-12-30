// The pages that need a running HarmonyOS (installing apps, files, a shell), several HarmonyOS side by side, and the look for a newer iDroidmony.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum Install {
    private static var keys: URL { Files.home.appendingPathComponent("sign") }; static var authorities: URL { Files.home.appendingPathComponent("authorities") }
    /// What prepare.cc adds to the publishers HarmonyOS trusts, at each start.
    static func trust() -> String { do { return Signer.trust(try Signer.keys(keys), roots().map(\.1)) } catch { print("the key for apps: \(error)"); return "" } }
    static func roots() -> [(URL, Data)] { ((try? Files.fm.contentsOfDirectory(at: authorities, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap { u in (try? Data(contentsOf: u)).map { (u, $0) } } }
    static func add(_ u: URL) throws { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }; let d = try Data(contentsOf: u); guard d.count < 1 << 20 else { throw Trouble(t("That is no certificate.", "这不是有效的证书。")) }; try Files.fm.createDirectory(at: authorities, withIntermediateDirectories: true); for c in try Signer.certificates(d) { try c.write(to: authorities.appendingPathComponent(String(Signer.subject(c) ?? "?").filter { $0.isLetter || $0.isNumber || $0 == " " }.suffix(60) + ".der")) } }

    /// HAP and HSP files, or an .app package, which is a zip of them. HarmonyOS' own package manager installs them. Signed ones keep their signature unless `anew`.
    static func run(_ m: Machine, _ files: [URL], anew: Bool, _ say: @escaping (String, Double) -> Void) throws -> String {
        guard let phone = m.phone, m.state == .running else { throw Trouble(t("Start HarmonyOS first.", "请先启动HarmonyOS。")) }; let dir = Files.fm.temporaryDirectory.appendingPathComponent("hap"); Files.remove(dir); try Files.fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { Files.remove(dir) }; let checks = t("Checking the package", "正在检查安装包"); say(checks, 0)
        var l: [URL] = []; func clean(_ s: String) -> String { String(s.split(separator: "/").last ?? "app.hap").filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || "._-".contains($0) }.suffix(80).description }
        for u in files { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }; let z = try Signer.Zip(u); let inner = u.pathExtension.lowercased() == "app" ? z.packages : []; if u.pathExtension.lowercased() == "app" { guard !inner.isEmpty, inner.count <= 200 else { throw Trouble(t("There is no HAP in it.", "里面没有HAP文件。")) }; for n in inner { let o = dir.appendingPathComponent("\(l.count)-\(clean(n))"); try z.take(n, to: o); l.append(o) } } else { var n = clean(u.lastPathComponent); if !n.lowercased().hasSuffix(".hap"), !n.lowercased().hasSuffix(".hsp") { n += ".hap" }; let o = dir.appendingPathComponent("\(l.count)-\(n)"); try Files.fm.copyItem(at: u, to: o); l.append(o) } }
        let about = try l.map { u -> (URL, Signer.About, Bool) in let z = try Signer.Zip(u); return (u, try Signer.about(z), z.signed) }; var send: [URL] = []; let k = try Signer.keys(keys)
        for (i, (u, a, signed)) in about.enumerated() { if signed && !anew { send.append(u); continue }; let o = dir.appendingPathComponent("s" + u.lastPathComponent), all = about.filter { $0.1.bundle == a.bundle }.flatMap { $0.1.permissions }; try Signer.hap(u, o, k, permissions: all) { p in say(t("Signing", "正在签名") + " \(i + 1)/\(about.count)", p) }; Files.remove(u); send.append(o) }
        let to = "/data/local/tmp/droidmony-\(Int(Date().timeIntervalSince1970))"; for (i, u) in send.enumerated() { try phone.put(u, "\(to)/\(u.lastPathComponent)") { p in say(t("Handing it over to HarmonyOS", "正在传给HarmonyOS") + " \(i + 1)/\(send.count)", p) } }
        say(t("HarmonyOS is installing", "HarmonyOS正在安装"), 1); let done = DispatchSemaphore(value: 0); var r = ""; m.run("chmod 755 \(to); chmod 644 \(to)/*; bm install -r -p \(to); rm -rf \(to)", inside: true) { r = $0; done.signal() }; guard done.wait(timeout: .now() + 180) == .success else { throw Trouble(t("HarmonyOS does not answer.", "HarmonyOS没有回应。")) }
        guard r.lowercased().contains("success") else { throw Refused(text: r.trimmingCharacters(in: .whitespacesAndNewlines), foreign: !anew && about.contains { $0.2 }) }; return Array(Set(about.map { $0.1.bundle })).sorted().joined(separator: ", ") }
    struct Refused: Error { let text: String, foreign: Bool }
}

struct InstallPage: View {
    @EnvironmentObject var m: Machine; @State private var pick = false; @State private var anew = false; @State private var busy = false; @State private var step = ""; @State private var part = 0.0; @State private var good = ""; @State private var bad = ""; @State private var last: [URL] = []; @State private var again = false; @State private var apps: [String] = []; @State private var gone: String?
    var body: some View { Form {
        Section { Button(t("Choose HAP or APP files…", "选择HAP或APP文件…")) { pick = true }.disabled(busy || m.state != .running); Toggle(t("Sign signed packages anew, too", "已签名的包也重新签名"), isOn: $anew); if busy { ProgressView(step, value: part) }; if !good.isEmpty { Label(t("Installed: ", "已安装：") + good, systemImage: "checkmark.circle.fill").foregroundColor(.green).font(.subheadline) }; if !bad.isEmpty { Text(bad).font(.footnote).foregroundColor(.red).textSelection(.enabled); if again { Button(t("Sign it anew and try again", "重新签名后再试")) { go(last, true) } } } }
            footer: { Text(t("Packages nobody has signed are signed on this phone with a key that only it has; HarmonyOS trusts it from its next start on. Apps that need HUAWEI's services or another device's certificate may not run.", "没有签名的安装包会用本机独有的密钥在手机上签名；HarmonyOS从下一次启动起信任这个密钥。依赖华为服务或绑定了其他设备证书的应用可能无法运行。")) }
        Section(t("Installed by you", "自行安装的应用")) { if apps.isEmpty { Text(t("None", "无")).foregroundColor(.secondary) }; ForEach(apps, id: \.self) { a in HStack { Text(a).font(.subheadline); Spacer(); Button(t("Remove", "卸载"), role: .destructive) { gone = a }.buttonStyle(.borderless) } } }
        }.fileImporter(isPresented: $pick, allowedContentTypes: [.data, .item], allowsMultipleSelection: true) { r in if case .success(let l) = r { go(l, anew) } }.confirmationDialog(t("Remove \(gone ?? "") with its data?", "卸载\(gone ?? "")并删除其数据？"), isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible) { Button(t("Remove", "卸载"), role: .destructive) { if let a = gone { m.run("bm uninstall -n \(a)", inside: true) { _ in DispatchQueue.main.async { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "installed-\(Settings.box)") ?? []).filter { $0 != a }, forKey: "installed-\(Settings.box)"); list() } } } } }
        .onAppear(perform: list).modifier(Close(n: t("Install apps", "安装应用"))) }
    private func list() { apps = UserDefaults.standard.stringArray(forKey: "installed-\(Settings.box)") ?? [] }
    private func go(_ l: [URL], _ new: Bool) { busy = true; good = ""; bad = ""; again = false; last = l; DispatchQueue.global(qos: .userInitiated).async { do { let n = try Install.run(m, l, anew: new) { s, p in DispatchQueue.main.async { step = s; part = p } }; DispatchQueue.main.async { busy = false; good = n; let k = "installed-\(Settings.box)"; UserDefaults.standard.set(Array(Set((UserDefaults.standard.stringArray(forKey: k) ?? []) + n.components(separatedBy: ", "))).sorted(), forKey: k); list() } } catch let e as Install.Refused { DispatchQueue.main.async { busy = false; bad = t("HarmonyOS does not take it:\n", "HarmonyOS拒绝安装：\n") + e.text; again = e.foreign } } catch { DispatchQueue.main.async { busy = false; bad = error.localizedDescription } } } }
}

/// The folder "Download" that HarmonyOS' file manager shows.
struct FilesPage: View {
    private static let place = "/data/service/el2/100/hmdfs/account/files/Docs/Download"
    @EnvironmentObject var m: Machine; @State private var pick = false; @State private var busy = ""; @State private var part = 0.0; @State private var bad = ""; @State private var files: [(String, Int64)] = []; @State private var share: Shared?
    struct Shared: Identifiable { let id = UUID(); let url: URL }
    var body: some View { Form {
        Section { Button(t("Bring files into HarmonyOS…", "导入文件到HarmonyOS…")) { pick = true }.disabled(!busy.isEmpty || m.state != .running); if !busy.isEmpty { ProgressView(busy, value: part) }; if !bad.isEmpty { Text(bad).font(.footnote).foregroundColor(.red) } } footer: { Text(t("They lie in HarmonyOS' file manager under Downloads. Its media library may see them only after its next start.", "文件会出现在HarmonyOS文件管理的“下载”中。图库等可能要到下次启动后才能看到。")) }
        Section(t("Downloads in HarmonyOS", "HarmonyOS的下载文件夹")) { if files.isEmpty { Text(t("Empty", "空")).foregroundColor(.secondary) }; ForEach(files, id: \.0) { f in Button { get(f.0) } label: { HStack { Text(f.0).foregroundColor(.primary).lineLimit(1); Spacer(); Text(size(f.1)).font(.footnote).foregroundColor(.secondary); Image(systemName: "square.and.arrow.up") } }.disabled(!busy.isEmpty) } }
        }.fileImporter(isPresented: $pick, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in if case .success(let l) = r { put(l) } }.sheet(item: $share) { s in ShareBox(url: s.url) }.onAppear(perform: list).modifier(Close(n: t("Files", "文件"))) }
    private func list() { m.run("cd '\(FilesPage.place)' && for f in *; do [ -f \"$f\" ] && echo \"$(stat -c %s \"$f\") $f\"; done", inside: true) { r in let l = r.split(separator: "\n").compactMap { x -> (String, Int64)? in let p = x.split(separator: " ", maxSplits: 1); guard p.count == 2, let n = Int64(p[0]) else { return nil }; return (String(p[1]), n) }; DispatchQueue.main.async { files = l } } }
    private func put(_ l: [URL]) { bad = ""; busy = " "; DispatchQueue.global(qos: .userInitiated).async { do { for u in l { let on = u.startAccessingSecurityScopedResource(); defer { if on { u.stopAccessingSecurityScopedResource() } }; let n = u.lastPathComponent.replacingOccurrences(of: "/", with: "_"); guard let p = m.phone else { throw Trouble(t("Start HarmonyOS first.", "请先启动HarmonyOS。")) }; try p.put(u, FilesPage.place + "/" + n) { x in DispatchQueue.main.async { busy = n; part = x } } } } catch { DispatchQueue.main.async { bad = error.localizedDescription } }; DispatchQueue.main.async { busy = ""; list() } } }
    private func get(_ n: String) { bad = ""; busy = n; part = 0; DispatchQueue.global(qos: .userInitiated).async { let d = Files.fm.temporaryDirectory.appendingPathComponent("out"); Files.remove(d); try? Files.fm.createDirectory(at: d, withIntermediateDirectories: true); let u = d.appendingPathComponent(n); do { guard let p = m.phone else { throw Trouble("") }; try p.get(FilesPage.place + "/" + n, u); DispatchQueue.main.async { busy = ""; share = Shared(url: u) } } catch { DispatchQueue.main.async { busy = ""; bad = error.localizedDescription } } } }
}
struct ShareBox: UIViewControllerRepresentable { let url: URL; func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }; func updateUIViewController(_ v: UIActivityViewController, context: Context) {} }

/// Commands as root, in HarmonyOS or beside it in the virtual machine's own Linux.
struct ShellPage: View {
    @EnvironmentObject var m: Machine; @AppStorage("beside") private var beside = false; @State private var line = ""; @State private var text = ""; @State private var busy = false; @State private var old: [String] = []; @FocusState private var on: Bool
    var body: some View { VStack(spacing: 0) {
        Picker("", selection: $beside) { Text("HarmonyOS").tag(false); Text(t("Virtual machine", "虚拟机")).tag(true) }.pickerStyle(.segmented).padding()
        ScrollViewReader { r in ScrollView { Text(text.isEmpty ? t("Commands run as root, each on its own, for two minutes at most.", "命令以root身份逐条运行，每条最长两分钟。") : text).font(.system(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).textSelection(.enabled); Color.clear.frame(height: 1).id("end") }.onChange(of: text) { _ in r.scrollTo("end", anchor: .bottom) } }
        HStack { Menu { ForEach(old.suffix(12).reversed(), id: \.self) { o in Button(o) { line = o } } } label: { Image(systemName: "clock.arrow.circlepath") }.disabled(old.isEmpty); TextField("#", text: $line).font(.system(.body, design: .monospaced)).textInputAutocapitalization(.never).autocorrectionDisabled().focused($on).onSubmit(go); if busy { ProgressView() } else { Button(action: go) { Image(systemName: "return") } } }.padding().background(.thinMaterial)
        }.onAppear { on = true }.modifier(Close(n: t("Shell", "终端"))) }
    private func go() { let c = line.trimmingCharacters(in: .whitespaces); guard !c.isEmpty, !busy else { return }; line = ""; busy = true; old.removeAll { $0 == c }; old.append(c); text += (text.isEmpty ? "" : "\n") + "# " + c + "\n"; m.run(c, inside: !beside) { r in DispatchQueue.main.async { busy = false; text = String((text + r).suffix(60000)); on = true } } }
}

/// Several HarmonyOS on the same firmware, each with apps and data of its own.
enum Boxes {
    static var all: [Int] { [0] + (UserDefaults.standard.array(forKey: "boxes") as? [Int] ?? []) }
    static func name(_ n: Int) -> String { UserDefaults.standard.string(forKey: "box-\(n)") ?? (n == 0 ? "HarmonyOS" : "HarmonyOS \(n + 1)") }
    static func add() { let n = (all.max() ?? 0) + 1; UserDefaults.standard.set(all.dropFirst() + [n], forKey: "boxes"); UserDefaults.standard.set(n, forKey: "box") }
    static func rename(_ n: Int, _ s: String) { let s = s.trimmingCharacters(in: .whitespacesAndNewlines); if s.isEmpty { UserDefaults.standard.removeObject(forKey: "box-\(n)") } else { UserDefaults.standard.set(s, forKey: "box-\(n)") } }
    static func remove(_ n: Int) { Files.remove(Files.data(n)); UserDefaults.standard.removeObject(forKey: "installed-\(n)"); guard n > 0 else { return }; UserDefaults.standard.set(all.dropFirst().filter { $0 != n }, forKey: "boxes"); UserDefaults.standard.removeObject(forKey: "box-\(n)"); if Settings.box == n { UserDefaults.standard.set(0, forKey: "box") } }
}
struct BoxesPage: View {
    @AppStorage("box") private var box = 0; @State private var all = Boxes.all; @State private var gone: Int?; @State private var named: Int?; @State private var name = ""
    var body: some View { Form { Section { ForEach(all, id: \.self) { n in Button { box = n } label: { HStack { Image(systemName: box == n ? "checkmark.circle.fill" : "circle").foregroundColor(blue); VStack(alignment: .leading) { Text(Boxes.name(n)).foregroundColor(.primary); Text(Files.has(Files.data(n)) ? size(Files.taken(Files.data(n))) : t("Not started yet", "尚未启动过")).font(.footnote).foregroundColor(.secondary) }; Spacer() } }.swipeActions { Button(t("Remove", "删除"), role: .destructive) { gone = n }; Button(t("Rename", "重命名")) { name = Boxes.name(n); named = n } } }; Button(t("Another HarmonyOS", "新建一个HarmonyOS")) { Boxes.add(); all = Boxes.all; box = Settings.box } }
            footer: { Text(t("All use the same firmware, but each has its own apps, data and settings. The chosen one starts next. The first start of each takes long. Swipe one to the left to rename or remove it.", "它们共用同一份固件，但各有自己的应用、数据和设置。下次启动选中的那个；每个的首次启动都很久。向左滑动可以重命名或删除。")) } }
        .confirmationDialog(t("Remove \(gone.map(Boxes.name) ?? "") with all its apps and data?", "删除\(gone.map(Boxes.name) ?? "")及其所有应用和数据？"), isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible) { Button(t("Remove", "删除"), role: .destructive) { if let n = gone { Boxes.remove(n); all = Boxes.all; box = Settings.box } } }
        .alert(t("Name", "名称"), isPresented: Binding(get: { named != nil }, set: { if !$0 { named = nil } })) { TextField("", text: $name); Button(t("Done", "完成")) { if let n = named { Boxes.rename(n, name); all = []; all = Boxes.all } }; Button(t("Cancel", "取消"), role: .cancel) {} }.modifier(Close(n: t("Several HarmonyOS", "多个HarmonyOS"))) }
}

/// Certificates whose apps HarmonyOS takes, too.
struct RootsPage: View {
    @State private var l = Install.roots(); @State private var pick = false; @State private var bad = ""
    var body: some View { Form { Section { ForEach(l, id: \.0) { r in Text(Signer.subject(r.1) ?? r.0.lastPathComponent).font(.footnote) }.onDelete { i in for k in i { Files.remove(l[k].0) }; l = Install.roots() }; Button(t("Add a certificate…", "添加证书…")) { pick = true }; if !bad.isEmpty { Text(bad).font(.footnote).foregroundColor(.red) } } footer: { Text(t("Root certificates of publishers whose apps HarmonyOS is to take besides those of its own list. Only add what you trust. Counts from the next start; swipe to remove.", "除系统自带名单外，HarmonyOS还应接受哪些发布者签名的应用。请只添加你信任的根证书。下次启动时生效，向左滑动可删除。")) } }
        .fileImporter(isPresented: $pick, allowedContentTypes: [.item]) { r in if case .success(let u) = r { do { try Install.add(u); bad = "" } catch { bad = error.localizedDescription }; l = Install.roots() } }.modifier(Close(n: t("Trusted publishers", "信任的发布者"))) }
}

/// Whether there is a newer iDroidmony. GitHub is asked once a day at most, with nothing but the question; formal releases only.
enum News {
    static let page = URL(string: "https://github.com/ZONGRUICHD-Rd/iDroidmony/releases/latest")!
    static func look(_ found: @escaping (String) -> Void) {
        let d = UserDefaults.standard, own = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"; func tell(_ v: String) { if newer(v, own) { DispatchQueue.main.async { found(v) } } }; if d.object(forKey: "news") != nil, !d.bool(forKey: "news") { return }; if let v = d.string(forKey: "newest") { tell(v) }; guard Date().timeIntervalSince1970 - d.double(forKey: "asked") > 86400 else { return }
        var q = URLRequest(url: URL(string: "https://api.github.com/repos/ZONGRUICHD-Rd/iDroidmony/releases/latest")!); q.timeoutInterval = 15; q.setValue("iDroidmony", forHTTPHeaderField: "User-Agent"); URLSession(configuration: .ephemeral).dataTask(with: q) { b, _, _ in guard let b, let j = try? JSONSerialization.jsonObject(with: b) as? [String: Any], let v = j["tag_name"] as? String, v.count < 30 else { return }; d.set(Date().timeIntervalSince1970, forKey: "asked"); d.set(v, forKey: "newest"); tell(v) }.resume() }
    static func newer(_ a: String, _ b: String) -> Bool { func n(_ s: String) -> [Int] { let s = s.hasPrefix("v") ? String(s.dropFirst()) : s; return (s.split(separator: "-").first ?? "").split(separator: ".").map { Int($0) ?? 0 } }; let x = n(a), y = n(b); for i in 0 ..< max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }; return b.contains("-") && !a.contains("-") }
}
/// How it runs, over the picture.
struct Gauge: View {
    @EnvironmentObject var m: Machine; @State private var line = ""; @State private var last: UInt64 = 0
    var body: some View { VStack { HStack { Text(line).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundColor(.white).padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.55)).clipShape(Capsule()); Spacer() }.padding(.leading, 16).padding(.top, 58); Spacer() }.allowsHitTesting(false)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in let n = m.screen.number, f = n >= last ? n - last : 0; last = n; let h = ["", t(" · warm", " · 偏热"), t(" · hot", " · 过热降频"), t(" · too hot", " · 严重过热")][min(3, ProcessInfo.processInfo.thermalState.rawValue)]; line = "\(f) fps · \(Memory.now.taken) MB\(h)" } }
}
