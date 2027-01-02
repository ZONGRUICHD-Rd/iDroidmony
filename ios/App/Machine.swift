// The virtual machine: its files, how it is started, and the line on which the app and the machine's first program (ios/guest/host.cc) talk.
import Foundation
import SwiftUI
import UIKit
import os

/// What the user can change. Kept in the app's preferences.
struct Settings {
    private static var d: UserDefaults { .standard }
    static func number(_ k: String, _ or: Int) -> Int { d.object(forKey: k) == nil ? or : d.integer(forKey: k) }
    /// Whether the phone's graphics chip draws HarmonyOS: then more dots and pictures cost next to nothing.
    static var chip: Bool { graphics != 0 && !noJit && Engine.has(.jit) }
    static var width: Int { number("width", chip ? 720 : 480) }
    /// How much lies on a computer's desktop: its height in HarmonyOS' own measure. The more, the smaller everything is.
    static var desk: Int { min(1200, max(400, number("desk", 600))) }
    /// How many pictures in a second: 30, 60 or, where the panel has them, 120.
    static var fps: Int { let n = number("fps", 0); return n <= 0 ? (chip ? 60 : 30) : min(max(n, 30), cool ? 60 : panel) }
    static let panel = max(60, UIScreen.main.maximumFramesPerSecond)
    static var moves: Bool { number("moves", 1) != 0 } // HarmonyOS' animations; never where the processors draw
    /// How much of HarmonyOS' liquid glass is drawn: 0 all of it, 1 what the Pura 70 has (the default), 2 the least. Always the least where the processors draw (ios/guest/prepare.cc).
    static var glass: Int { number("glass", 1) }
    static var cores: Int { let n = number("cores", 0); return n > 0 ? n : max(2, min(6, ProcessInfo.processInfo.activeProcessorCount)) }
    static var memory: Int { number("memory", 0) } // MB, 0: as much as iOS gives
    static var stored: Int { number("stored", 0) } // memory in a file: 0 if it has to be, 1 always, 2 never
    static var graphics: Int { number("graphics", 1) } // 0: the processors draw, 1 MoltenVK, 2 KosmicKrisp
    static var noJit: Bool { d.bool(forKey: "noJit") }
    /// Less heat and a longer battery: 60 pictures in a second at most, and the machine's slower processors stay on the efficient cores. The phone's own low power mode asks for the same.
    static var cool: Bool { d.bool(forKey: "cool") || ProcessInfo.processInfo.isLowPowerModeEnabled }
    /// Which of several HarmonyOS on the same firmware: each has its own data disk (Boxes).
    static var box: Int { number("box", 0) }
    static var turns: Bool { number("turns", 1) != 0 } // HarmonyOS hears how the phone is held
    static var slow: Int { number("slow", 0) } // how many times slower time runs in the machine, 0: by how fast it is
    static func text(_ k: String) -> String { (d.string(forKey: k) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum Files {
    static let fm = FileManager.default
    static let home: URL = { var u = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HarmonyOS"); try? fm.createDirectory(at: u, withIntermediateDirectories: true); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v); return u }()
    static let logs: URL = { let u = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs"); try? fm.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    static func image(_ n: String, _ k: Kind = Boxes.kind) -> URL { home.appendingPathComponent(k.mark + n + ".img") }
    static var data: URL { data(Settings.box) }; static func data(_ box: Int) -> URL { home.appendingPathComponent(box == 0 ? "data.img" : "data-\(box).img") }; static var about: URL { about(Boxes.kind) }; static func about(_ k: Kind) -> URL { home.appendingPathComponent(k.mark + "firmware.txt") }; static var flag: URL { home.appendingPathComponent("running") }
    /// What the run was doing last: "jit" (the debugger prepares the memory), "boot" (on the screen, HarmonyOS starts), "run" (on the screen, its desktop is there), "rest" (in the background, where the user closes apps). A run that ends by itself takes the note away.
    static func doing(_ s: String) { try? Data(s.utf8).write(to: flag) }; static func before(_ s: String) -> Bool { (try? String(contentsOf: flag, encoding: .utf8)) == s }; static let before = (try? String(contentsOf: flag, encoding: .utf8)) ?? ""
    static func has(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }
    static var installed: Bool { installed(Boxes.kind) }; static func installed(_ k: Kind) -> Bool { has(about(k)) && Firmware.needed.allSatisfy { has(image($0, k)) } }
    static var free: Int64 { (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0 }
    /// Room that is really taken: the data's file is mostly holes.
    static func taken(_ u: URL) -> Int64 { Int64((try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0) }
    static func resource(_ n: String) -> URL { Bundle.main.bundleURL.appendingPathComponent("guest/" + n) }
    static func remove(_ u: URL) { try? fm.removeItem(at: u) }

    /// The empty data disk: a file of 64 GB of which only the few places exist that ios/guest/sparse.py has listed.
    static func makeData() throws {
        var b = Data(); let z = Inflater(); try z.feed(Data(contentsOf: resource("data.sparse")), last: true) { b.append($0) }; print("data.sparse: \(b.count) bytes, \(z.ended ? "whole" : "cut off")"); guard z.ended, b.count > 16, b.u32(0) == 0x50534d44, b.u32(4) == 1 else { throw Trouble("data.sparse") }
        let new = home.appendingPathComponent("data.new"); remove(new); fm.createFile(atPath: new.path, contents: nil); let f = try FileHandle(forWritingTo: new); try f.truncate(atOffset: b.u64(8)); var i = 16
        while i + 16 <= b.count { let at = b.u64(i), n = Int(truncatingIfNeeded: b.u64(i + 8)); guard n >= 0, n <= b.count - i - 16 else { throw Trouble("data.sparse: \(i)") }; try f.seek(toOffset: at); try f.write(contentsOf: b[i + 16 ..< i + 16 + n]); i += 16 + n }; try f.close(); remove(data); try fm.moveItem(at: new, to: data)
    }
}

final class Machine: ObservableObject {
    enum State: Equatable { case off, starting(String), running, stopping, ended, failed(String) }
    @Published var state: State = .off
    @Published var asleep = false
    @Published var film: URL? // HarmonyOS' boot film (Film.swift)
    @Published var again = "" // why HarmonyOS is started once more
    private var chipping = false
    private var coming: (name: String, kind: String, size: Int, all: Data)?
    private(set) var width = 720, height = 1560; let screen = Screen(); private var ctl: Wire?, sound: Sound?; private(set) var phone: Phone?; private var lend: Phone.Lend?, share: ((UInt32, UnsafeMutablePointer<Int>) -> UnsafeMutableRawPointer?)?, turned = -1, waiting: [String: (String) -> Void] = [:], n = 0; private let lock = NSLock(); private var live = false, startFps = 60, startBattery = (100, 4), bgObserver: Any?
    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return live }
    func currentPhone() -> Phone? { lock.lock(); defer { lock.unlock() }; return phone }
    private func currentCtl() -> Wire? { lock.lock(); defer { lock.unlock() }; return ctl }
    private func currentHold() -> (@convention(c) (Int32) -> Void)? { lock.lock(); defer { lock.unlock() }; return hold }
    /// SwiftUI tells of the background a little later, maybe too late for the graphics chip.
    init() { bgObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.rest(true) } }
    deinit { if let bgObserver { NotificationCenter.default.removeObserver(bgObserver) } }
    private(set) var note = ""
    /// Which kind this run is of. A computer's lies on its side.
    private(set) var kind = Kind.phone; var lies: Bool { kind == .pc || UserDefaults.standard.bool(forKey: "lies") /* for tests with the firmware of a phone */ }

    let boot = Boot(); private var plain = false, closing = false
    /// `plain`: also without JIT, which takes hours.
    func start(_ size: CGSize, plain: Bool = false) {
        guard state == .off else { return }; self.plain = plain; kind = Boxes.kind; let w = min(size.width, size.height), h = max(size.width, size.height); width = Settings.width / 8 * 8; height = Int(CGFloat(width) * min(max(h / w, 1.6), 2.3)) / 8 * 8
        if lies { height = width; width = Int(CGFloat(height) * min(max((h - 2 * Turner.hole) / w, 1.3), 2.3)) / 8 * 8; Turner.lie() } // beside the camera hole and the round corners: a computer has something in every corner
        _ = Settings.panel; startFps = Settings.fps; UIDevice.current.isBatteryMonitoringEnabled = true; startBattery = Machine.battery()
        state = .starting(t("Starting the virtual machine", "正在启动虚拟机")); film = Films.here
        DispatchQueue.global(qos: .userInitiated).async { do { try self.launch() } catch { self.set(.failed(error.localizedDescription)) } }
    }
    private func set(_ s: State) { DispatchQueue.main.async { if case .failed = self.state { return }; if s == .ended, self.closing { exit(0) }; self.lock.lock(); self.live = s == .running; self.lock.unlock(); if s == .running, self.film != nil { withAnimation(.easeOut(duration: 0.5)) { self.state = s } } else { self.state = s } } }

    /// How much memory the machine gets. iOS ends an app that takes more than it may; memory that lies in a file of the app does not count, but it wears the storage and is slower.
    private func memory() -> (Int, Bool) { let may = Int(os_proc_available_memory() >> 20), room = may - 700, want = Settings.memory; if Settings.stored == 1 { return (want > 0 ? want : 4096, true) }
        if want > 0 { return (want, Settings.stored == 0 && want > room) }; if room >= 2048 || Settings.stored == 2 { return (max(1536, min(4096, room / 256 * 256)), false) }; return (3072, true) }

    private func launch() throws {
        _ = Files.before; _ = LastRun.it; for l in ["qemu.log", "machine.log"] { let u = Files.logs.appendingPathComponent(l), o = Files.logs.appendingPathComponent("last-" + l); if Files.has(u) { Files.remove(o); try? FileManager.default.moveItem(at: u, to: o) } }
        Engine.write(to: Files.logs.appendingPathComponent("qemu.log")); Files.doing("start")
        if Boxes.kind == .pc { Spare.once(Files.image("sys_prod")) }
        if !Files.has(Files.data) { print("making the data disk"); try Files.makeData() }
        let run = FileManager.default.temporaryDirectory.appendingPathComponent("vm"); Files.remove(run); try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        if Engine.jit && !Settings.noJit { try fast(run); return }
        guard plain else { Files.remove(Files.flag); throw Trouble(t("JIT has just gone off, before HarmonyOS could start. Close iOSmony, switch JIT on again and tap Start at once.", "启动前JIT刚好失效了。请关闭iOSmony，重新启用JIT，然后马上点“启动”。")) }; DispatchQueue.main.async { self.boot.slowly = true }
        let kind = Engine.Kind.plain, (mb, stored) = memory(); note = "QEMU · \(Settings.cores) × CPU · \(mb) MB\(stored ? "*" : "")"
        func q(_ s: String) -> String { s.replacingOccurrences(of: ",", with: ",,") }
        var a = ["-L", Files.resource("qemu").path, "-nodefaults", "-no-user-config", "-name", "Droidmony", "-machine", "virt,gic-version=3" + (stored ? ",memory-backend=ram" : ""), "-cpu", "max,pauth=off,sve=off,sme=off,cntfrq=62500000", "-smp", "\(Settings.cores)", "-m", "\(mb)M",
                 "-accel", "tcg,thread=multi,tb-size=256"]
        if stored { a += ["-object", "memory-backend-file,id=ram,size=\(mb)M,mem-path=\(q(run.appendingPathComponent("ram").path)),share=on"] }
        a += ["-kernel", Files.resource("kernel").path, "-initrd", Files.resource("initrd").path, "-append", words(), "-no-reboot", "-display", "none", "-vnc", "unix:v", "-serial", "file:" + Files.logs.appendingPathComponent("machine.log").path]
        func disk(_ n: String, _ u: URL, _ ro: Bool) { a += ["-drive", "if=none,id=\(n),format=raw,file.locking=off,file=\(q(u.path))" + (ro ? ",readonly=on" : ",cache=writeback,discard=unmap"), "-device", "virtio-blk-pci,drive=\(n),serial=\(n)"] }
        for p in Firmware.wanted where Files.has(Files.image(p)) { disk(p, Files.image(p), true) }; disk("guest", Files.resource("guest.erofs"), true); disk("data", Files.data, false)
        a += ["-device", "virtio-gpu-pci,xres=\(width),yres=\(height)", "-netdev", "user,id=net", "-device", "virtio-net-pci,netdev=net,romfile=", "-device", "virtio-rng-pci", "-device", "virtio-serial-pci"]
        for p in ["ctl", "snd", "dev"] { a += ["-chardev", "socket,id=\(p),path=\(p),server=on,wait=off", "-device", "virtserialport,chardev=\(p),name=moe.n4tsu.droidmony.\(p)"] }
        try Engine.run(kind, a, folder: run) { Files.remove(Files.flag); Files.remove(run); self.set(.ended) }
        try join(); try screen.connect(Wire("v"))
    }
    private lazy var began = (box: Settings.box, apps: Apps.chosen(Settings.box)) // which HarmonyOS this run is, and the choice of apps it began with
    private func join() throws { let c = try Wire("ctl"); lock.lock(); ctl = c; lock.unlock(); sound = Sound(try Wire("snd")); let p = Phone(try Wire("dev"), trust: Install.trust, apps: { [began] in began.apps ?? "" }, shared: share, lend: lend); p.light.say = { [weak self] v in self?.say("L \(v)") }; lock.lock(); phone = p; lock.unlock(); asked(); tellTime(); Thread.detachNewThread { self.listen(c) }; if Settings.turns, !lies { DispatchQueue.main.async { UIDevice.current.beginGeneratingDeviceOrientationNotifications(); NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.turn() }; self.turn() } } }
    /// Quarters as Android counts them. The app itself stays upright: HarmonyOS turns its own pages.
    private func turn() { let q: Int; switch UIDevice.current.orientation { case .portrait: q = 0; case .landscapeLeft: q = 1; case .landscapeRight: q = 3; case .portraitUpsideDown: guard UIDevice.current.userInterfaceIdiom == .pad else { return }; q = 2; default: return }; if q != turned { turned = q; say("V \(q)") } }
    /// The machine stands still while the app is in the background.
    private var hold: (@convention(c) (Int32) -> Void)?; func rest(_ on: Bool) { if on { screen.rest(true) }; currentPhone()?.rest(on); currentHold()?(on ? 1 : 0); if !on { screen.rest(false) } }
    /// With JIT: Droidmony's own engine.
    private func fast(_ run: URL) throws {
        let e = try Engine.Own(), has = Int(ProcessInfo.processInfo.physicalMemory >> 20), stood = Files.before == "jit", jit = (has > 11000 && !stood ? 512 : 256) << 20 /* when it is full everything is translated anew, with all processors standing still. But the debugger writes to each page of it while the app stands still, and all of it counts for the app: with 1024 (0.1.3 test 1 and 2) a phone got no further than here. Half of it if the last start has ended here */; func own(_ s: String) -> UnsafePointer<CChar> { UnsafePointer(strdup(s)!) }
        set(.starting(t("Preparing the memory for JIT. The app stands still meanwhile. After more than two minutes: close iOSmony and StikDebug (or LiveContainer), then open them again.", "正在为JIT准备内存，期间应用会停住。如果超过两分钟，请完全关闭iOSmony和StikDebug（或LiveContainer），再重新打开。"))); usleep(400_000) // the debugger stops the whole app: this has to be on the screen by then
        UserDefaults.standard.removeObject(forKey: "jitTrying"); if stood { print("the last start did not get past JIT") }; let began = Date(); Files.doing("jit"); var c = DmConfig(); let refused = e.jit(jit, &c.jit_rx, &c.jit_rw); Files.doing(refused == nil ? "boot" : "start"); if refused == nil { print("JIT: \(jit >> 20) MB in \(Int(Date().timeIntervalSince(began) * 1000)) ms") }; if let no = refused { let s = String(cString: no), alone = s.contains("no debugger") || s.contains("nobody"); throw Trouble((alone ? t("The debugger has not answered. Close the app completely, open it, switch JIT on with its button and tap Start at once. In LiveContainer also choose this app's script for JIT anew (jit.js).", "调试器没有回应。请完全关闭应用后重新打开，用首页的按钮启用JIT，然后马上点“启动”。使用LiveContainer时，还要在它的应用设置里重新选择JIT脚本（jit.js）。") : t("The memory for JIT did not get ready. Please report the line below.", "JIT内存没有准备好。请把下面这行反馈给我们。")) + "\n" + s) }; c.jit = jit
        // the machine's memory does not count for the app's limit if iOS allows it; the phone has to have it all the same
        if LastRun.it.fell == nil, Files.before == "boot" || Files.before == "run" && Memory.step == 0 { Memory.step += 1; print("iOS has ended the last run (\(LastRun.it.numbers)): less memory for the machine from now on, step \(Memory.step)") }
        var mb = Settings.memory > 0 ? Settings.memory : Memory.ladder[Memory.step]; c.ram = e.apart(mb << 20); if c.ram == nil { mb = min(mb, max(2048, (Int(os_proc_available_memory() >> 20) - 900) / 256 * 256)) }
        let n = min(4, Settings.cores); c.cpus = Int32(n); c.memory = Int32(mb); c.width = UInt32(width); c.height = UInt32(height); c.kernel = own(Files.resource("kernel").path); c.initrd = own(Files.resource("initrd").path); c.words = own(words() + " drmy.jit=1"); let d = Engine.drivers; if !d.isEmpty { setenv("MVK_CONFIG_LOG_LEVEL", "1", 1); setenv("MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS", "0", 1); /* a frame is made into Metal orders by a thread of its own while the machine goes on with the next one */ setenv("MVK_CONFIG_SHOULD_MAXIMIZE_CONCURRENT_COMPILATION", "1", 1); setenv("MVK_CONFIG_RESUME_LOST_DEVICE", "1", 1); c.apart = c.ram != nil && Memory.metal(e.apart(1 << 20), 1 << 20) ? 1 : 0; c.vulkan = own(d.joined(separator: "\n")) }; for w in (UserDefaults.standard.string(forKey: "env") ?? "").split(separator: ",") { let p = w.split(separator: "=", maxSplits: 1).map(String.init); if p.count == 2 { setenv(p[0], p[1], 1) } } /* for comparing: ios/tools/vphone.py */; c.serial = own(Files.logs.appendingPathComponent("machine.log").path); c.ports = (own("ctl"), own("snd"), own("dev")); note = "JIT · \(n) × CPU · \(mb) MB · \(Engine.drivers.isEmpty ? "CPU" : "GPU")"; print(note, c.ram == nil ? "counted" : "not counted", c.apart != 0 ? "graphics not counted" : "graphics counted", "limit \(Memory.now)", "rights \(Memory.wanted.map { Memory.has($0.name).map { $0 ? 1 : 0 } ?? -1 })", String(cString: c.words))
        var disks: Int32 = 0; withUnsafeMutableBytes(of: &c.disk) { r in let d = r.bindMemory(to: DmDisk.self); var k = 0; func add(_ n: String, _ u: URL, _ ro: Bool) { d[k] = DmDisk(name: own(n), path: own(u.path), readonly: ro ? 1 : 0); k += 1 }
            for p in Firmware.wanted where Files.has(Files.image(p)) { add(p, Files.image(p), true) }; add("guest", Files.resource("guest.erofs"), true); add("data", Files.data, false); disks = Int32(k) }; c.disks = disks
        c.me = Unmanaged.passUnretained(screen).toOpaque(); c.picture = { me, p, w, h, row in guard let me, let p else { return }; Unmanaged<Screen>.fromOpaque(me).takeUnretainedValue().show(p, Int(w), Int(h), Int(row)) }
        c.layers = { me, n, l, k, w, h in guard let me else { return }; Unmanaged<Screen>.fromOpaque(me).takeUnretainedValue().show(n, UnsafeBufferPointer(start: l, count: Int(k)), Int(w), Int(h)) }; screen.shown = e.shown; screen.stay = 0.9 / Double(max(1, startFps)) // a little less than one: the panel makes whole steps of it
        lock.lock(); hold = e.hold; lock.unlock(); share = { e.shared($0, $1) }; lend = { id, use in var n = 0, hold: Int32 = -1; let p = e.borrow(id, &n, &hold); use(p.map { ($0, n) }); if p != nil { e.back(hold) } }
        var known = -1; func warmth() { let p = ProcessInfo.processInfo, h = max(p.thermalState.rawValue, Settings.cool ? 2 : 0); e.heat(Int32(h)); if h != known { known = h; print("heat: \(p.thermalState.rawValue), the engine is told \(h)") } }; warmth()
        for n in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange, UserDefaults.didChangeNotification] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in warmth() } }
        try Engine.run(e, c, folder: run) { r in print("end: \(r)"); Files.remove(run); if r == 2 { Files.doing("gave up"); self.set(.failed(t("The engine has given up; the logs say more.", "引擎已停止运行，详情见日志。"))) } else { Files.remove(Files.flag); self.set(.ended) } }
        running = true; NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in print("iOS warns: memory is short, \(Memory.now), the phone has \(Memory.free) MB free") }; Thread.detachNewThread { var last = 0, k = 0; while true { let m = Memory.now; if abs(m.taken - last) > 200 || k % 5 == 0 { last = m.taken; print("memory: \(m.taken) MB taken, \(m.left) MB left, the phone has \(Memory.free) MB free, \(Int(Date().timeIntervalSince(began))) s in") }; k += 1; sleep(k < 180 ? 1 : 5) } } // if iOS ends the app, the last log tells how much it had
        try join()
    }
    private var running = false, up = false; /// The user closes apps from outside: what ends then has not crashed.
    func seen(_ on: Bool) { if running, state != .ended, Files.has(Files.flag) { Files.doing(on ? (up ? "run" : "boot") : "rest") } }
    private func words() -> String { // %XX for what a word of the kernel's command line cannot hold
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-_./:+"); func e(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: ok.intersection(CharacterSet(charactersIn: Unicode.Scalar(33)...Unicode.Scalar(126)))) ?? "" }
        let (l, s) = startBattery; var m = ["w": "\(width)", "h": "\(height)", "hz": "\(startFps)", "kind": kind.rawValue, "dpi": "\(lies ? height * 160 / Settings.desk : width * 160 / 360)", "zone": TimeZone.current.identifier, "battery": "\(l)", "charging": "\(s)", "apps": began.apps == nil ? "few" : "some", "slow": "\(Settings.slow)", "anim": Settings.moves ? "" : "0", "glass": "\(Settings.glass)", "film": Films.word, "drivers": UserDefaults.standard.bool(forKey: "oldDrivers") ? "old" : ""]
        for (k, v) in ["device.name": "name", "device.model": "model", "device.serial": "serial"] { m[k] = Settings.text(v) }
        return "console=ttyAMA0 loglevel=6 panic=-1 " + m.filter { !$0.value.isEmpty }.map { "drmy.\($0.key)=\(e($0.value))" }.sorted().joined(separator: " ") }
    /// Android's numbers for the battery's state: 1 charging, 2 discharging, 4 full.
    static func battery() -> (Int, Int) { let d = UIDevice.current; let l = d.batteryLevel < 0 ? 100 : Int(d.batteryLevel * 100 + 0.5); return (l, d.batteryState == .full ? 4 : d.batteryState == .charging ? 1 : d.batteryState == .unknown ? 4 : 2) }

    private func listen(_ c: Wire) {
        defer { lock.lock(); let rest = waiting; waiting = [:]; if ctl === c { ctl = nil }; lock.unlock(); for (_, f) in rest { f("") } }
        var b = Data(); while let d = c.some(65536) { b.append(d); while let i = b.firstIndex(of: 10) { heard(String(decoding: b[b.startIndex ..< i], as: UTF8.self)); b = Data(b[(i + 1)...]) } }
    }
    private func heard(_ l: String) { let w = l.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init); DispatchQueue.main.async { self.boot.heard() }; switch w[0] {
        case "hello": tellTime(); set(.starting(t("Preparing HarmonyOS", "正在准备HarmonyOS")))
        case "state": switch w.count > 1 ? w[1] : "" { case "preparing": set(.starting(t("Preparing HarmonyOS", "正在准备HarmonyOS"))); DispatchQueue.main.async { self.asleep = false }; case "cleaning": DispatchQueue.main.async { self.boot.cleaned = true }; case "starting": set(.starting(t("HarmonyOS is starting", "HarmonyOS正在启动"))); DispatchQueue.main.async { self.asleep = false; self.boot.programs = 0; self.boot.apps = 0; self.boot.had = 0; self.boot.desktop = false }; case "running": set(.running); DispatchQueue.main.async { self.up = true; if Files.before("boot") { Files.doing("run") } }; currentPhone()?.light.start(); case "stopping", "off": set(.stopping); default: break }
        case "apps": if w.count == 3, let n = Int(w[1]), let all = Int(w[2]) { DispatchQueue.main.async { if n > self.boot.apps { self.boot.stuck = nil }; if self.boot.apps == 0 { self.boot.had = n }; self.boot.apps = n; self.boot.all = all } }
        case "offer": if w.count == 3 { Apps.offered(w[2]) }
        case "chosen": if let c = began.apps { Apps.done(began.box, c) }
        case "installs": if w.count == 2, let n = Int(w[1]) { DispatchQueue.main.async { self.boot.installs = n } }
        case "boot": let k = l.split(separator: " ").compactMap { Int($0) }; if k.count == 5 { DispatchQueue.main.async { self.boot.programs = k[1]; self.boot.busy = k[2]; self.boot.desktop = k[4] == 1 } }
        case "stuck": let c = w.dropFirst().joined(separator: " "); DispatchQueue.main.async { self.boot.stuck = c }
        case "chip?": if !chipping { chipping = true; DispatchQueue.global(qos: .userInitiated).async { do { for (n, d) in try Chip.make() { self.say("Q \(n) \(d.base64EncodedString())") }; self.say("Q.") } catch { print("the security chip's certificates: \(error)") }; DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.chipping = false } } }
        case "film": if w.count == 3 { let k = w[2].split(separator: " ").map(String.init); if k.count == 2, ["mp4", "zip"].contains(k[0]), let n = Int(k[1]), n > 0, n < 100 << 20 { coming = (w[1], k[0], n, Data(capacity: n)) } }
        case "film+": if w.count == 2, let d = Data(base64Encoded: w[1]) { coming?.all.append(d) }
        case "film.": if let c = coming, c.all.count == c.size, let u = Films.keep(c.name, c.kind, c.all) { print("the boot film: \(c.kind), \(c.size) bytes"); DispatchQueue.main.async { self.film = u } } else { print("the boot film did not arrive whole: \(coming?.all.count ?? 0) of \(coming?.size ?? 0)") }; coming = nil
        case "reveal": DispatchQueue.main.async { withAnimation { self.film = nil } } // the desktop is there, and the machine cannot tell why the start does not end
        case "again": let c = w.dropFirst().joined(separator: " "); DispatchQueue.main.async { self.again = t("HarmonyOS did not get to its desktop and is started again, with more careful settings.", "HarmonyOS没有进入桌面，正在用更稳妥的设置重新启动。") + (c.isEmpty ? "" : "\n" + t("Crashed: ", "崩溃的程序：") + c) }
        case "asleep": let z = w.count > 1 && w[1] == "1"; DispatchQueue.main.async { self.asleep = z }
        case "error": set(.failed(w.dropFirst().joined(separator: " ")))
        case "R": guard w.count == 3 else { return }; lock.lock(); let f = waiting.removeValue(forKey: w[1]); lock.unlock(); f?(w[2].replacingOccurrences(of: "\\\\", with: "\u{1}").replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\u{1}", with: "\\"))
        default: break } }
    private let out = DispatchQueue(label: "orders", qos: .userInteractive) // the machine may be slow to listen
    func say(_ l: String) { guard let c = currentCtl() else { return }; out.async { c.send(Data((l + "\n").utf8)) } }
    /// Runs a command: in HarmonyOS, or beside it with the tools of the virtual machine.
    func run(_ c: String, inside: Bool, _ done: @escaping (String) -> Void) {
        lock.lock(); guard let wire = ctl else { lock.unlock(); done(""); return }; n += 1; let id = "\(n)"; waiting[id] = done; lock.unlock()
        let cmd = "\(inside ? "C" : "X") \(id) " + c.replacingOccurrences(of: "\n", with: "; ") + "\n"
        out.async { if !wire.send(Data(cmd.utf8)) { self.lock.lock(); let f = self.waiting.removeValue(forKey: id); self.lock.unlock(); f?("") } }
    }
    /// For tests (ios/tools/vphone.py, "run"), where the switch is on: what is written into ask.txt is done in HarmonyOS, answer.txt is what it said.
    private func asked() { guard UserDefaults.standard.bool(forKey: "asks") else { return }; let a = Files.logs.appendingPathComponent("ask.txt"), o = Files.logs.appendingPathComponent("answer.txt"); Thread.detachNewThread { [weak self] in while let self { Thread.sleep(forTimeInterval: 1); guard let c = try? String(contentsOf: a, encoding: .utf8), !c.isEmpty else { continue }; Files.remove(a); self.run(c.trimmingCharacters(in: .whitespacesAndNewlines), inside: true) { r in try? r.write(to: o, atomically: true, encoding: .utf8) } } } }
    func finger(_ s: Int, _ p: CGPoint?) { if let p { say("T \(s) \(max(0, min(width - 1, Int(p.x)))) \(max(0, min(height - 1, Int(p.y))))") } else { say("U \(s)") } }
    func key(_ c: Int, _ on: Bool) { say("K \(c) \(on ? 1 : 0)") }
    func press(_ c: Int) { key(c, true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.key(c, false) } }
    /// The machine's clock stands still while iOS lets the app sleep.
    func tellTime() { say("N \(Int64(Date().timeIntervalSince1970 * 1000))") }
    func tellBattery() { let (l, s) = Machine.battery(); say("B \(l) \(s)") }
    /// Out of a start that gets nowhere: the machine writes what it still has, then the app ends.
    func close() { closing = true; Files.remove(Files.flag); guard currentCtl() != nil else { exit(0) }; set(.stopping); say("H"); DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) } }
    func off() { guard currentCtl() != nil else { close(); return }; set(.stopping); say("OFF") }
    func pull() { Files.remove(Files.flag); guard currentCtl() != nil else { exit(0) }; set(.stopping); say("H"); DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if case .failed = self.state { return }; if self.state != .ended { exit(0) } } } // if it does not even do that
}
