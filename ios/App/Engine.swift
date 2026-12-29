// QEMU inside the app: the emulator of UTM (ios/tools/engine.py) is a library here and runs on a thread of the app, since iOS lets an app start no other program. It can run once in the life of the app.
import Foundation

enum Engine {
    enum Kind: String { case plain, jit }
    /// CS_DEBUGGED: a debugger (StikDebug, SideStore...) has allowed this app to make programs of its own. Only then can QEMU translate the machine's program into the phone's own instructions; without it, it strings
    /// ready pieces together (UTM's "TCTI"), which is several times slower.
    /// From iOS 26 on a debugger has to take part in every such step, which the engine alone cannot ask for: there it is always the slow one.
    static var jit: Bool { if #available(iOS 26, *) { return false }; var f: UInt32 = 0; return csops(getpid(), 0, &f, 4) == 0 && f & 0x10000000 != 0 && has(.jit) }
    static func binary(_ k: Kind) -> URL { let n = k == .jit ? "qemu-aarch64-softmmu-jit" : "qemu-aarch64-softmmu"; return Bundle.main.bundleURL.appendingPathComponent("Frameworks/\(n).framework/\(n)") }
    static func has(_ k: Kind) -> Bool { FileManager.default.fileExists(atPath: binary(k).path) }
    private(set) static var started = false

    typealias Init = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Void; typealias Loop = @convention(c) () -> Int32; typealias Cleanup = @convention(c) (Int32) -> Void
    /// From here on what the app and QEMU say goes to the log, also where they fall.
    static func write(to log: URL) {
        let f = open(log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644); if f >= 0 { dup2(f, 1); dup2(f, 2); close(f); setvbuf(stdout, nil, _IOLBF, 0) }
        for s in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] { signal(s) { n in // where the app fell goes to the log too
            var at = [UnsafeMutableRawPointer?](repeating: nil, count: 48); let c = backtrace(&at, 48); dprintf_(2, "signal \(n)\n"); backtrace_symbols_fd(&at, c, 2); signal(n, SIG_DFL); raise(n) } }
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

/// One end of a unix socket on which QEMU listens.
final class Wire {
    let fd: Int32; private let lock = NSLock()
    /// QEMU opens its sockets while it starts: tried again for a while.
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
