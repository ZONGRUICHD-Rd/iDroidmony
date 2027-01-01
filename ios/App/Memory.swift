// How much memory iOS lets this app have, and how it gives more: Apple's "Increased Memory Limit" has to be switched on for the App ID with which the app was signed (inside LiveContainer: LiveContainer's). GetMoreRam
// (https://github.com/hugeBlack/GetMoreRam) does that with the user's own Apple ID. It has no licence, so none of its code is here: this page says whether it is needed, fetches it from its author, and leads through it.
import Metal
import SwiftUI
import UIKit
import os

enum Memory {
    static let wanted: [(name: String, what: () -> String)] = [("com.apple.developer.kernel.increased-memory-limit", { t("Increased memory limit", "提高内存上限") }), ("com.apple.developer.kernel.extended-virtual-addressing", { t("Extended addresses", "扩展虚拟地址") }), ("com.apple.developer.kernel.increased-debugging-memory-limit", { t("Increased limit with a debugger", "调试时提高内存上限") })]
    /// What the running program has really been signed with, as the kernel knows it. nil: it does not say.
    static let rights: [String: Any]? = { var head = [UInt8](repeating: 0, count: 8); guard csops(getpid(), 7, &head, 8) != 0, errno == ERANGE else { return nil }; let n = head[4...].reduce(0) { $0 << 8 | Int($1) }; guard n > 8, n < 1 << 20 else { return nil }
        var all = [UInt8](repeating: 0, count: n); guard csops(getpid(), 7, &all, n) == 0 else { return nil }; return (try? PropertyListSerialization.propertyList(from: Data(all[8...]), format: nil)) as? [String: Any] }()
    static func has(_ n: String) -> Bool? { rights.map { $0[n] as? Bool ?? false } }
    /// What the app has taken that counts, and what is left until iOS ends it, in MB.
    static var now: (taken: Int, left: Int) { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size); let k = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return (k == KERN_SUCCESS ? Int(i.phys_footprint >> 20) : 0, Int(os_proc_available_memory() >> 20)) }
    static var phone: Int { Int(ProcessInfo.processInfo.physicalMemory >> 20) }
    /// What the whole phone has free at this moment, in MB. iOS ends the largest app when that runs out, whatever the app's own limit says.
    static var free: Int { var i = vm_statistics64_data_t(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size); let k = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }; return k == KERN_SUCCESS ? (Int(i.free_count) + Int(i.purgeable_count)) * Int(vm_kernel_page_size) >> 20 : 0 }
    /// How much the machine gets, in MB: the first where nothing has gone wrong yet, and one further after each start that iOS has ended. Only phones with 12 GB have been seen to carry their first one.
    static let ladder: [Int] = phone > 11000 ? [5120, 4096, 3072, 2560] : phone > 7000 ? [3072, 2560, 2048] : [2560, 2048, 1536]
    static var step: Int { get { let d = UserDefaults.standard; return min(max(d.integer(forKey: "lessMemory"), d.bool(forKey: "less") ? 1 : 0), ladder.count - 1) } set { UserDefaults.standard.set(min(newValue, ladder.count - 1), forKey: "lessMemory") } }

    /// Whether the graphics chip reads and writes memory that does not count for the app's limit: tried once with a small piece, for the engine gives Metal such memory only then (dm_mem_apart in ios/engine/venus.c).
    static func metal(_ piece: UnsafeMutableRawPointer?, _ size: Int) -> Bool {
        guard let piece, let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let a = d.makeBuffer(bytesNoCopy: piece, length: size, options: .storageModeShared, deallocator: nil), let b = d.makeBuffer(length: size, options: .storageModeShared) else { return false }
        let half = size / 2, p = piece.bindMemory(to: UInt32.self, capacity: size / 4), o = b.contents().bindMemory(to: UInt32.self, capacity: size / 4); for i in 0 ..< half / 4 { p[i] = UInt32(i) &* 16777619 }
        // from there, and back into its other half
        guard let c = q.makeCommandBuffer(), let e = c.makeBlitCommandEncoder() else { return false }; e.copy(from: a, sourceOffset: 0, to: b, destinationOffset: 0, size: half); e.endEncoding(); guard let f = c.makeBlitCommandEncoder() else { return false }; f.copy(from: b, sourceOffset: 0, to: a, destinationOffset: half, size: half); f.endEncoding(); c.commit(); c.waitUntilCompleted(); guard c.status == .completed else { return false }
        for i in 0 ..< half / 4 where o[i] != UInt32(i) &* 16777619 || p[half / 4 + i] != o[i] { return false }; return true }
}

/// How the run before this one ended, out of its log, which is still there until the next start: whether iOS has ended the app, or it fell itself, and where.
struct LastRun {
    let fell: String? /* the signal, and the part of the app */, taken: Int?, left: Int?, free: Int?, after: Int?
    static let it = LastRun((try? Data(contentsOf: Files.logs.appendingPathComponent("qemu.log"))).map { String(decoding: $0.suffix(200_000), as: UTF8.self) } ?? "")
    init(_ log: String) {
        let l = log.components(separatedBy: "\n"); var f: String?
        // "signal 11" (the engine adds where), then one line for each place: number, part, address, name + how far
        if let i = l.lastIndex(where: { $0.hasPrefix("signal ") && Int($0.dropFirst(7).prefix { $0 != " " }) != nil }) { var part: [String] = []; for x in l[(i + 1)...].prefix(40) { let w = x.split(separator: " ").map(String.init); if w.count > 3, Int(w[0]) != nil, w[2].hasPrefix("0x"), !w[1].hasPrefix("libsystem_"), w[1] != "???" { part.append(w[1]) } }
            // the first is this app's own handler, which writes these lines
            f = l[i] + (part.dropFirst().first.map { " · " + $0 } ?? "") }
        fell = f
        func n(_ s: String, _ before: String) -> Int? { guard let r = s.range(of: before) else { return nil }; let d = String(s[..<r.lowerBound].reversed().prefix(while: { $0.isNumber })); return Int(String(d.reversed())) }
        let m = l.last { $0.hasPrefix("memory: ") } ?? ""; taken = n(m, " MB taken"); left = n(m, " MB left"); free = n(m, " MB free"); after = n(m, " s in")
    }
    var words: String {
        if Files.before == "jit" { return t("It stopped while the memory for JIT was prepared. Close iDroidmony and StikDebug (or LiveContainer) completely, open iDroidmony, switch JIT on with its button and tap Start.", "上次停在为JIT准备内存这一步。请完全关闭iDroidmony和StikDebug（或LiveContainer），重新打开iDroidmony，用这里的按钮启用JIT，再点“启动”。") }
        if let f = fell { return t("A part of the app crashed. Please report this line:", "应用的一个部分崩溃了，请把下面这行反馈给我们：") + "\n" + f }
        guard ["boot", "run"].contains(Files.before) else { return t("The logs may say why.", "日志里或许有原因。") }
        let had = Memory.ladder[Memory.step], next = Memory.ladder[min(Memory.step + (Files.before == "boot" ? 1 : Memory.step == 0 ? 1 : 0), Memory.ladder.count - 1)]
        return t("iOS probably ended the app because it took too much memory.", "很可能是占用内存过多，被iOS结束了。") + " " + (Settings.memory > 0 ? t("Set “Memory” in the settings to Automatic, or choose less.", "请在设置里把“内存”改为“自动”，或选小一些。") : next == had && Inside.kind == .ultimate ? t("HarmonyOS has only \(had) MB already. Refreshing LiveContainer once with the SideStore inside it may let the app use more.", "HarmonyOS已经只用\(had) MB。用LiveContainer内置的SideStore刷新一次LiveContainer，或许能让应用多用一些内存。") : next == had ? t("HarmonyOS has only \(had) MB already; “More memory” below says how iOS allows the app more.", "HarmonyOS已经只用\(had) MB；下面的“更多内存”说明了如何让iOS允许应用多用一些。") : t("The next start gives HarmonyOS \(next) MB.", "下次启动会自动只给HarmonyOS \(next) MB。")) + " " + t("It also helps to close other apps.", "关闭其他应用也有帮助。") }
    /// The numbers, for a picture of the screen that is sent to us.
    var numbers: String { var a: [String] = [Files.before, "\(Memory.phone) MB"]; if let v = taken { a.append("taken \(v)") }; if let v = left { a.append("left \(v)") }; if let v = free { a.append("free \(v)") }; if let v = after { a.append("\(v) s") }; return a.joined(separator: " · ") }
}
@_silgen_name("csops") private func csops(_ pid: pid_t, _ op: UInt32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int32

struct MemoryPage: View {
    static let ipa = "https://github.com/hugeBlack/GetMoreRam/releases/download/nightly/GetMoreRam.ipa", home = URL(string: "https://github.com/hugeBlack/GetMoreRam")!
    @State private var now = Memory.now; @State private var missing = false
    private func gb(_ mb: Int) -> String { String(format: "%.1f GB", Double(mb) / 1024) }
    /// LiveContainer installs an app from an address.
    private var install: URL? { var c = URLComponents(); c.scheme = "livecontainer"; c.host = "install"; c.queryItems = [URLQueryItem(name: "url", value: MemoryPage.ipa)]; return c.url }
    var body: some View { Form {
        Section { line(t("The phone's memory", "手机内存"), gb(Memory.phone)); line(t("This app may use", "本应用的内存上限"), now.left > 0 ? gb(now.taken + now.left) : t("Unknown", "未知")); line(t("Taken now", "当前占用"), gb(now.taken))
            ForEach(Memory.wanted, id: \.name) { r in HStack { Text(r.what()); Spacer(); switch Memory.has(r.name) { case true?: Label(t("On", "已开启"), systemImage: "checkmark.circle.fill").foregroundColor(.green); case false?: Label(t("Off", "未开启"), systemImage: "minus.circle").foregroundColor(.secondary); default: Text(t("Unknown", "未知")).foregroundColor(.secondary) } } }
        } header: { Text(t("What iOS allows", "iOS允许的内存")) } footer: { Text(t("Read from the running app's own signature. Inside LiveContainer it is LiveContainer's.", "读取自当前运行程序的签名。在LiveContainer中运行时，这里是LiveContainer的签名。")) }
        Section { Button(t("Install GetMoreRam in LiveContainer", "在LiveContainer中安装GetMoreRam")) { missing = false; guard let u = install else { return }; UIApplication.shared.open(u, options: [:]) { ok in if !ok { missing = true } } }; if missing { Text(t("LiveContainer did not open. Download the IPA and install it yourself.", "没有打开LiveContainer，请下载IPA后自行安装。")).font(.footnote).foregroundColor(.red) }
            Link(t("Download its IPA", "下载GetMoreRam的IPA"), destination: URL(string: MemoryPage.ipa)!); Link(t("GetMoreRam on GitHub", "GetMoreRam项目主页"), destination: MemoryPage.home)
        } header: { Text(t("Get more", "获取更多内存")) } footer: { Text(t("1. Open GetMoreRam and sign in, in its settings, with the Apple ID that signed LiveContainer (or this app).\n2. App IDs › Refresh, choose LiveContainer (or this app), tap “Add Increased Memory Limit”.\n3. Refresh or install LiveContainer (or this app) anew with SideStore or AltStore: only a new signature has it.\n4. Come back here: “Increased memory limit” above should say On.\n\nLiveContainer-Ultimate can ask for it by itself: look for “iRAM+” in it first.\n\nGetMoreRam is another project's app. You give your Apple ID to it, not to iDroidmony.",
            "1. 打开GetMoreRam，在它的设置里登录签名LiveContainer（或本应用）时用的Apple ID。\n2. 进入App IDs并刷新，选择LiveContainer（或本应用），点“Add Increased Memory Limit”。\n3. 用SideStore或AltStore刷新或重新安装LiveContainer（或本应用），重新签名后才会生效。\n4. 回到这里，上面的“提高内存上限”应显示“已开启”。\n\nLiveContainer-Ultimate自带内存权限申请，可以先在它里面找“iRAM+”。\n\nGetMoreRam是另一个项目的应用，Apple ID由它使用，iDroidmony不会接触。")) }
        Section { Text(t("HarmonyOS' own memory does not count for this limit where iOS allows that, and from this version on neither does most of what the graphics chip uses. The engine's log says “not counted” then.", "在iOS允许的情况下，HarmonyOS自身的内存不计入这个上限；从这个版本起，图形芯片使用的大部分内存也不再计入。生效时引擎日志中会显示“not counted”。")).font(.footnote).foregroundColor(.secondary) }
    }.onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in now = Memory.now }.modifier(Close(n: t("Memory", "内存"))) }
    private func line(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).foregroundColor(.secondary).monospacedDigit() } }
}
