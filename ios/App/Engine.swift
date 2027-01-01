// What runs the machine: a library in the app, on threads of the app, since iOS lets an app start no other program. It can run once in the life of the app. With JIT it is Droidmony's own engine (ios/engine), without it UTM's QEMU (ios/tools/engine.py).
import Foundation

enum Engine {
    enum Kind: String { case plain, jit }
    /// CS_DEBUGGED: a debugger (StikDebug, SideStore...) has allowed this app to make programs of its own. Only then can the engine run the machine's program nearly as it is; without it, QEMU strings
    /// ready pieces together (UTM's "TCTI"), which is far too slow.
    /// From iOS 26 on the debugger also has to prepare the memory for it. The engine asks for that when it starts (dm_jit in ios/engine/apple.c, answered by our script for StikDebug, jit.js), but only while the debugger is there.
    static var jit: Bool { if UserDefaults.standard.bool(forKey: "jitAnyway") { return has(.jit) }; var f: UInt32 = 0; guard has(.jit), csops(getpid(), 0, &f, 4) == 0, f & 0x10000000 != 0 else { return false }; return !guarded || traced }
    /// iOS 26 and later (Darwin 25). Not #available: an app built with an older SDK (Xcode 16) is told a smaller number there.
    private static let guarded: Bool = { var s = [CChar](repeating: 0, count: 32), n = 31; return sysctlbyname("kern.osrelease", &s, &n, nil, 0) == 0 && atoi(s) >= 25 }()
    /// Whether a debugger is attached at this moment.
    private static var traced: Bool { var i = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, m: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]; return sysctl(&m, 4, &i, &n, nil, 0) == 0 && i.kp_proc.p_flag & P_TRACED != 0 }
    /// Has StikDebug (https://github.com/StikDebug/StikDebug) start this app again with JIT; from iOS 26 on with the script jit.js, which goes along in the link.
    static var ask: URL? {
        var c = URLComponents(); c.scheme = "stikjit"; c.host = "enable-jit"; c.queryItems = [URLQueryItem(name: "bundle-id", value: Chooser.signed ?? Bundle.main.bundleIdentifier ?? "")]
        if guarded { guard let u = Bundle.main.url(forResource: "jit", withExtension: "js"), let d = try? Data(contentsOf: u) else { return nil }; c.queryItems?.append(URLQueryItem(name: "script-data", value: d.base64EncodedString())); c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") }
        return c.url }
    static let helper = URL(string: "https://github.com/StikDebug/StikDebug#how-to-enable-jit")!
    static func binary(_ k: Kind) -> URL { let n = k == .jit ? "machine" : "qemu-aarch64-softmmu"; return Bundle.main.bundleURL.appendingPathComponent("Frameworks/\(n).framework/\(n)") }
    static func has(_ k: Kind) -> Bool { FileManager.default.fileExists(atPath: binary(k).path) }
    private(set) static var started = false

    typealias Init = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Void; typealias Loop = @convention(c) () -> Int32; typealias Cleanup = @convention(c) (Int32) -> Void
    /// From here on what the app and QEMU say goes to the log, also where they fall.
    static func write(to log: URL) {
        let f = open(log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644); if f >= 0 { dup2(f, 1); dup2(f, 2); close(f); setvbuf(stdout, nil, _IOLBF, 0) }
        for s in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] { signal(s) { n in // where the app fell goes to the log too
            var at = [UnsafeMutableRawPointer?](repeating: nil, count: 48); let c = backtrace(&at, 48); dprintf_(2, "signal \(n)\n"); backtrace_symbols_fd(&at, c, 2); signal(n, SIG_DFL); raise(n) } }
    }
    /// What of the engine's functions (ios/engine/board.h) is needed. It is not there in every app: the simulator's has none.
    struct Own { let create: @convention(c) (UnsafePointer<DmConfig>?) -> UnsafePointer<CChar>?, run: @convention(c) () -> Int32, jit: @convention(c) (Int, UnsafeMutablePointer<UnsafeMutableRawPointer?>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafePointer<CChar>?, apart: @convention(c) (Int) -> UnsafeMutableRawPointer?, hold: @convention(c) (Int32) -> Void, heat: @convention(c) (Int32) -> Void, shown: @convention(c) (UInt64, Int32) -> Void, shared: @convention(c) (UInt32, UnsafeMutablePointer<Int>?) -> UnsafeMutableRawPointer?, borrow: @convention(c) (UInt32, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int32>?) -> UnsafeMutableRawPointer?, back: @convention(c) (Int32) -> Void
        init() throws { guard let h = dlopen(Engine.binary(.jit).path, RTLD_NOW | RTLD_LOCAL) else { throw Trouble(String(cString: dlerror())) }; func f(_ n: String) throws -> UnsafeMutableRawPointer { guard let p = dlsym(h, n) else { throw Trouble(n) }; return p }
            create = unsafeBitCast(try f("dm_create"), to: (@convention(c) (UnsafePointer<DmConfig>?) -> UnsafePointer<CChar>?).self); run = unsafeBitCast(try f("dm_run"), to: (@convention(c) () -> Int32).self); jit = unsafeBitCast(try f("dm_jit"), to: (@convention(c) (Int, UnsafeMutablePointer<UnsafeMutableRawPointer?>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafePointer<CChar>?).self); apart = unsafeBitCast(try f("dm_apart"), to: (@convention(c) (Int) -> UnsafeMutableRawPointer?).self); hold = unsafeBitCast(try f("dm_hold"), to: (@convention(c) (Int32) -> Void).self); heat = unsafeBitCast(try f("dm_heat"), to: (@convention(c) (Int32) -> Void).self); shown = unsafeBitCast(try f("dm_shown"), to: (@convention(c) (UInt64, Int32) -> Void).self); shared = unsafeBitCast(try f("dm_shared"), to: (@convention(c) (UInt32, UnsafeMutablePointer<Int>?) -> UnsafeMutableRawPointer?).self); borrow = unsafeBitCast(try f("dm_borrow"), to: (@convention(c) (UInt32, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int32>?) -> UnsafeMutableRawPointer?).self); back = unsafeBitCast(try f("dm_give_back"), to: (@convention(c) (Int32) -> Void).self) } }
    /// The Vulkan drivers for the phone's graphics chip (out of UTM's release), the chosen one in front: MoltenVK, and Mesa's KosmicKrisp, which needs iOS 26. Empty: HarmonyOS draws with the processors.
    static var drivers: [String] { let g = Settings.graphics; if g == 0 { return [] }; var n = ["MoltenVK"]; if guarded { n.insert("vulkan_kosmickrisp", at: g == 1 ? 1 : 0) }; return n.map { Bundle.main.bundleURL.appendingPathComponent("Frameworks/\($0).framework/\($0)").path }.filter { FileManager.default.fileExists(atPath: $0) } }
    /// Starts Droidmony's own engine. The strings and the structure live as long as the app.
    static func run(_ e: Own, _ c: DmConfig, folder: URL, ended: @escaping (Int32) -> Void) throws {
        precondition(!started); started = true; chdir(folder.path); let p = UnsafeMutablePointer<DmConfig>.allocate(capacity: 1); p.initialize(to: c); if let no = e.create(p) { throw Trouble(String(cString: no)) }
        let th = Thread { ended(e.run()) }; th.stackSize = 8 << 20; th.qualityOfService = .userInitiated; th.name = "processor 0"; th.start()
    }
    /// Starts QEMU; `ended` is called when the machine is switched off. If it cannot start it ends the whole app (exit): the next start shows the log then.
    static func run(_ kind: Kind, _ args: [String], folder: URL, ended: @escaping () -> Void) throws {
        precondition(!started)
        print("loading \(kind.rawValue)"); guard let h = dlopen(binary(kind).path, RTLD_NOW | RTLD_LOCAL) else { throw Trouble(String(cString: dlerror())) }
        guard let a = dlsym(h, "qemu_init"), let b = dlsym(h, "qemu_main_loop"), let c = dlsym(h, "qemu_cleanup") else { throw Trouble("QEMU: " + String(cString: dlerror())) }
        started = true; let start = unsafeBitCast(a, to: Init.self), loop = unsafeBitCast(b, to: Loop.self), cleanup = unsafeBitCast(c, to: Cleanup.self)
        chdir(folder.path) // the sockets' names must be short
        let words = ["qemu-system-aarch64"] + args; print(words.joined(separator: " ")); let v = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: words.count + 1); for (i, w) in words.enumerated() { v[i] = strdup(w) }; v[words.count] = nil
        let th = Thread { start(Int32(words.count), v); let r = loop(); cleanup(r); ended() }; th.stackSize = 8 << 20; th.qualityOfService = .userInteractive; th.name = "QEMU"; th.start()
    }
}
private func dprintf_(_ f: Int32, _ s: String) { _ = s.utf8CString.withUnsafeBufferPointer { write(f, $0.baseAddress!, $0.count - 1) } }
@_silgen_name("csops") private func csops(_ pid: pid_t, _ op: UInt32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int32

/// One end of a unix socket on which the engine listens.
final class Wire {
    let fd: Int32; private let lock = NSLock()
    /// It opens its sockets while it starts: tried again for a while.
    init(_ name: String, patience: TimeInterval = 30) throws {
        let end = Date().addingTimeInterval(patience); while true {
            let s = socket(AF_UNIX, SOCK_STREAM, 0); var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); withUnsafeMutableBytes(of: &a.sun_path) { p in p.copyBytes(from: name.utf8.prefix(p.count - 1)) }
            let n = socklen_t(MemoryLayout<sockaddr_un>.size); let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, n) } }
            if r == 0 { fd = s; var one: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, 4); return }
            let e = errno; close(s); if Date() > end { throw Trouble("\(name): " + String(cString: strerror(e))) }; usleep(100_000) } }
    func close_() { shutdown(fd, SHUT_RDWR) }
    @discardableResult func send(_ d: Data) -> Bool { lock.lock(); defer { lock.unlock() }; return d.withUnsafeBytes { r in var k = 0; while k < r.count { let n = write(fd, r.baseAddress! + k, r.count - k); if n <= 0 { return false }; k += n }; return true } }
    func read(_ p: UnsafeMutableRawPointer, _ n: Int) -> Bool { var k = 0; while k < n { let r = Darwin.read(fd, p + k, n - k); if r <= 0 { return false }; k += r }; return true }
    func read(_ n: Int) -> Data? { var d = Data(count: n); return d.withUnsafeMutableBytes { read($0.baseAddress!, n) } ? d : nil }
    func some(_ n: Int) -> Data? { var d = Data(count: n); let r = d.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!, n) }; return r > 0 ? d.prefix(r) : nil }
}
