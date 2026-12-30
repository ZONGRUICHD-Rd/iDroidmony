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

    /// Whether the graphics chip reads and writes memory that does not count for the app's limit: tried once with a small piece, for the engine gives Metal such memory only then (dm_mem_apart in ios/engine/venus.c).
    static func metal(_ piece: UnsafeMutableRawPointer?, _ size: Int) -> Bool {
        guard let piece, let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let a = d.makeBuffer(bytesNoCopy: piece, length: size, options: .storageModeShared, deallocator: nil), let b = d.makeBuffer(length: size, options: .storageModeShared) else { return false }
        let half = size / 2, p = piece.bindMemory(to: UInt32.self, capacity: size / 4), o = b.contents().bindMemory(to: UInt32.self, capacity: size / 4); for i in 0 ..< half / 4 { p[i] = UInt32(i) &* 16777619 }
        // from there, and back into its other half
        guard let c = q.makeCommandBuffer(), let e = c.makeBlitCommandEncoder() else { return false }; e.copy(from: a, sourceOffset: 0, to: b, destinationOffset: 0, size: half); e.endEncoding(); guard let f = c.makeBlitCommandEncoder() else { return false }; f.copy(from: b, sourceOffset: 0, to: a, destinationOffset: half, size: half); f.endEncoding(); c.commit(); c.waitUntilCompleted(); guard c.status == .completed else { return false }
        for i in 0 ..< half / 4 where o[i] != UInt32(i) &* 16777619 || p[half / 4 + i] != o[i] { return false }; return true }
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
