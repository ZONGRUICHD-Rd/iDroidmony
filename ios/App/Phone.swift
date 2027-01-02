// The phone's own parts for HarmonyOS: vibration, motion sensors, flashlight, brightness, microphone, camera, the video chip; and files on their way in and out. HarmonyOS' drivers ask the machine's first program (ios/guest/phone.cc), and that asks here
// (protocol/phone.h). What Main.java, screen.cc, camera.cc and video.h do with Android's means.
import AVFoundation
import CoreHaptics
import CoreMotion
import UIKit

final class Phone {
    enum K { static let answer: UInt32 = 1, land: UInt32 = 2, vibrate: UInt32 = 3, light: UInt32 = 4, sensors: UInt32 = 5, sensor: UInt32 = 6, sensed: UInt32 = 7, torch: UInt32 = 8, cameras: UInt32 = 9, camera: UInt32 = 10, set: UInt32 = 11, shot: UInt32 = 12, shut: UInt32 = 13, frame: UInt32 = 14, photo: UInt32 = 15, mic: UInt32 = 16, micShut: UInt32 = 17, heard: UInt32 = 18, video: UInt32 = 19, videoDo: UInt32 = 20, videoShut: UInt32 = 21, file: UInt32 = 22, part: UInt32 = 23, end: UInt32 = 24, fetch: UInt32 = 25, fetched: UInt32 = 26, apps: UInt32 = 27 }
    /// A picture's own memory in the machine, for as long as the last part runs.
    typealias Lend = (UInt32, ((UnsafeMutableRawPointer, Int)?) -> Void) -> Void
    private let wire: Wire, shared: ((UInt32, UnsafeMutablePointer<Int>) -> UnsafeMutableRawPointer?)?, lend: Lend?, trust: () -> String, apps: () -> String
    private let haptics = Haptics(), work = DispatchQueue(label: "phone", qos: .userInitiated, attributes: .concurrent), lens = DispatchQueue(label: "camera", qos: .userInitiated), lock = NSLock()
    private lazy var motion = Motion { [weak self] d in self?.tell(K.sensed, 0, d) }
    private var ears: [UInt32: Ear] = [:], films: [UInt32: (Decoder, DispatchQueue)] = [:], open: Lens?, waits: [UInt32: (Data) -> Void] = [:], comes: [UInt32: (Data) -> Void] = [:], n: UInt32 = 1 << 30
    let light = Light()

    init(_ w: Wire, trust: @escaping () -> String, apps: @escaping () -> String, shared: ((UInt32, UnsafeMutablePointer<Int>) -> UnsafeMutableRawPointer?)?, lend: Lend?) {
        wire = w; self.trust = trust; self.apps = apps; self.shared = shared; self.lend = lend
        let th = Thread { [self] in while let h = w.read(16) { let n = Int(h.u32(12)); guard h.u32(0) == 0x31564544, n <= 1 << 20, let d = n == 0 ? Data() : w.read(n) else { print("phone: the machine says something strange"); break }; hear(h.u32(4), h.u32(8), d) } }; th.name = "phone"; th.qualityOfService = .userInitiated; th.start()
    }
    @discardableResult func tell(_ kind: UInt32, _ id: UInt32, _ d: Data = Data()) -> Bool { var o = Data(capacity: 16 + d.count); for v in [0x31564544, kind, id, UInt32(d.count)] { o.put(v) }; o.append(d); return wire.send(o) }
    private func answer(_ id: UInt32, _ d: Data) { tell(K.answer, id, d) }
    private func answer(_ id: UInt32, _ v: Int32) { var d = Data(); d.put(UInt32(bitPattern: v)); answer(id, d) }
    private func memory(_ id: UInt32, _ need: UInt64) -> (UnsafeMutableRawPointer, Int)? { var n = 0; guard let p = shared?(id, &n), UInt64(n) >= need else { print("phone: no common memory \(id)"); return nil }; return (p, n) }

    private func hear(_ kind: UInt32, _ id: UInt32, _ d: Data) {
        switch kind {
        case K.answer: lock.lock(); let f = waits.removeValue(forKey: id); lock.unlock(); f?(d)
        case K.land: work.async { self.answer(id, Data(self.trust().utf8)) }
        case K.apps: work.async { self.answer(id, Data(self.apps().utf8)) }
        case K.vibrate: if d.count >= 180 { haptics.play(d) }
        case K.light: if d.count == 4 { light.harmony(Int(d.u32(0))) }
        case K.sensors: answer(id, motion.list())
        case K.sensor: if d.count == 16 { motion.order(d.u32(0), Int32(bitPattern: d.u32(4)), Int(Int32(bitPattern: d.u32(8)))) }
        case K.torch: work.async { self.answer(id, d.count == 4 ? Lens.torch(d.f32(0)) : -22) }
        case K.cameras: lens.async { self.answer(id, Lens.list()) }
        case K.camera: lens.async { self.camera(id, d) }
        case K.set: lens.async { if let l = self.open, l.id == id { l.set(d) } }
        case K.shot: lens.async { if let l = self.open, l.id == id { l.shoot(d) } else { self.tell(K.photo, id, Lens.failed(d.count >= 44 ? d.u32(40) : 0)) } }
        case K.shut: let c = d.count == 4 ? d.u32(0) : 0; lens.async { if let l = self.open, l.id == c { self.lock.lock(); self.open = nil; self.lock.unlock(); l.close() }; self.answer(id, 0) }
        case K.frame: if d.count == 4 { let s = Int(d.u32(0)); lock.lock(); let l = open; lock.unlock(); if let l, l.id == id { l.free(s) } }
        case K.mic: guard d.count == 16 else { answer(id, -22); return }; let e = Ear(rate: Double(d.u32(0)), channels: Int(d.u32(4)), kind: Int(d.u32(8))) { [weak self, s = d.u32(12)] x in self?.tell(K.heard, s, x) }; lock.lock(); let old = ears.updateValue(e, forKey: d.u32(12)); lock.unlock(); old?.stop(); answer(id, 0); e.start()
        case K.micShut: lock.lock(); let e = ears.removeValue(forKey: id); lock.unlock(); e?.stop()
        case K.video: work.async { self.film(id, d) }
        case K.videoDo: guard d.count == 8 + MemoryLayout<Decoder.Order>.size else { answer(id, Data()); return }; lock.lock(); let f = films[d.u32(0)]; lock.unlock(); guard let (c, q) = f else { answer(id, Data()); return }; q.async { let o = d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: Decoder.Order.self) }; var r = o; if d.u32(4) != 0, let l = self.lend { l(d.u32(4)) { r = c.act(o, to: $0.map { ($0.0, min($0.1, Int(clamping: o.size))) }) } } else { r = c.act(o) }; self.answer(id, withUnsafeBytes(of: r) { Data($0) }) }
        case K.videoShut: let v = d.count == 4 ? d.u32(0) : 0; lock.lock(); let f = films.removeValue(forKey: v); lock.unlock(); if let (c, q) = f { q.async { c.close(); self.answer(id, 0) } } else { answer(id, 0) }
        case K.fetched: lock.lock(); let f = comes[id]; if d.isEmpty { comes[id] = nil }; lock.unlock(); f?(d)
        default: break }
    }
    private func film(_ id: UInt32, _ d: Data) { guard d.count == 32, !UserDefaults.standard.bool(forKey: "noFilm"), let (p, n) = memory(d.u32(0), d.u64(16)) else { answer(id, -1); return }; let c = Decoder(hevc: d.u32(8) == 1, p, n, out: Int(d.u64(24))); lock.lock(); films[d.u32(4)] = (c, DispatchQueue(label: "film", qos: .userInitiated)); lock.unlock(); answer(id, 0) }
    /// The struct PhoneCamera behind the camera's number.
    private func camera(_ id: UInt32, _ d: Data) {
        guard d.count == 8 + 56 else { answer(id, Data()); return }; var c = Data(d.suffix(56)); let me = d.u32(0); func no(_ e: Int32) { c.put(at: 40, UInt32(bitPattern: e)); answer(id, c) }; guard let (p, n) = memory(c.u32(0), c.u64(8)) else { no(-12); return }
        if let l = open { lock.lock(); open = nil; lock.unlock(); l.close() }; let (l, e) = Lens.make(me, c, p, n) { [weak self] k, x in self?.tell(k, me, x) }; guard let l else { no(e); return }; lock.lock(); open = l; lock.unlock(); answer(id, l.about(c)); l.start() }

    // ---- files ----
    /// Brings a file into HarmonyOS. Not on the main thread.
    func put(_ u: URL, _ path: String, _ progress: (Double) -> Void = { _ in }) throws {
        let f = try FileHandle(forReadingFrom: u); defer { try? f.close() }; let all = Double(max(1, (try? f.seekToEnd()) ?? 1)); try f.seek(toOffset: 0); let done = DispatchSemaphore(value: 0); var bad: String?; lock.lock(); n += 1; let id = n; waits[id] = { bad = String(decoding: $0, as: UTF8.self); done.signal() }; lock.unlock(); defer { lock.lock(); waits.removeValue(forKey: id); lock.unlock() }; let gone = Trouble(t("HarmonyOS does not answer.", "HarmonyOS没有回应。"))
        guard tell(K.file, id, Data(path.utf8)) else { throw gone }; var k = 0.0; while let d = try f.read(upToCount: 1 << 18), !d.isEmpty { guard tell(K.part, id, d) else { throw gone }; k += Double(d.count); progress(k / all) }; guard tell(K.end, id) else { throw gone }; guard done.wait(timeout: .now() + 120) == .success else { throw gone }; if let bad, !bad.isEmpty { throw Trouble(bad) } }
    /// Gets a file out of HarmonyOS.
    func get(_ path: String, _ u: URL) throws {
        Files.fm.createFile(atPath: u.path, contents: nil); let f = try FileHandle(forWritingTo: u); let done = DispatchSemaphore(value: 0), io = NSLock(); var closed = false, writeErr: Error?
        lock.lock(); n += 1; let id = n; comes[id] = { d in if d.isEmpty { done.signal(); return }; io.lock(); defer { io.unlock() }; guard !closed, writeErr == nil else { return }; do { try f.write(contentsOf: d) } catch { writeErr = error } }; lock.unlock()
        defer { lock.lock(); comes.removeValue(forKey: id); lock.unlock(); io.lock(); closed = true; try? f.close(); io.unlock() }
        let gone = Trouble(t("HarmonyOS does not answer.", "HarmonyOS没有回应。"))
        guard tell(K.fetch, id, Data(path.utf8)) else { throw gone }; guard done.wait(timeout: .now() + 600) == .success else { throw gone }
        io.lock(); let err = writeErr; io.unlock(); if let err { throw err }
    }
    /// The app goes to the background: iOS takes camera and microphone away by itself, but not the light.
    func rest(_ on: Bool) { light.rest(on); if on { haptics.stop() } }
}

extension Data {
    func f32(_ o: Int) -> Float { Float(bitPattern: u32(o)) }
    mutating func put(_ v: UInt32) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
    mutating func put(_ v: Float) { put(v.bitPattern) }
    mutating func put(at o: Int, _ v: UInt32) { var d = Data(); d.put(v); replaceSubrange(startIndex + o ..< startIndex + o + 4, with: d) }
}

/// VibMsg (protocol/vib.h) with the phone's Taptic Engine.
final class Haptics {
    private let engine: CHHapticEngine? = { guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, let e = try? CHHapticEngine() else { return nil }; e.playsHapticsOnly = true; e.isAutoShutdownEnabled = true; return e }(); private var player: CHHapticPatternPlayer?; private let q = DispatchQueue(label: "haptics", qos: .userInteractive)
    func stop() { q.async { try? self.player?.stop(atTime: CHHapticTimeImmediate); self.player = nil } }
    func play(_ d: Data) { guard let engine else { return }; if d.u32(0) == 0 { stop(); return }; q.async { [self] in var l: [CHHapticEvent] = [], at = 0.0
        func strength(_ a: Int) -> Float { a < 0 ? 0.7 : Float(min(255, max(1, a))) / 255 }; func hum(_ ms: Int, _ a: Float) { l.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: a), CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4)], relativeTime: at, duration: Double(ms) / 1000)) }; func tap(_ a: Float, _ s: Float) { l.append(CHHapticEvent(eventType: .hapticTransient, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: a), CHHapticEventParameter(parameterID: .hapticSharpness, value: s)], relativeTime: at)) }
        switch d.u32(0) { case 1: let ms = Int(min(30000, d.u32(4))), a = strength(Int(Int32(bitPattern: d.u32(8)))); if ms <= 25 { tap(a, 0.6) } else { hum(ms, a) }
        case 2: switch d.u32(12) { case 1: tap(0.45, 0.8); case 2: tap(1, 0.4); case 3: tap(0.8, 0.6); at = 0.12; tap(0.8, 0.6); case 4: tap(0.4, 0.2); default: tap(0.75, 0.6) }
        case 3: for i in 0 ..< Int(min(32, d.u32(16))) { let ms = Int(min(30000, d.u32(20 + 4 * i))), a = Int(d[d.startIndex + 148 + i]); if a > 0, ms > 0 { if ms <= 25 { tap(strength(a), 0.6) } else { hum(ms, strength(a)) } }; at += Double(ms) / 1000 }
        default: return }
        do { try engine.start(); if #available(iOS 13.0, *) { try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true) }; try? player?.stop(atTime: CHHapticTimeImmediate); player = try engine.makePlayer(with: CHHapticPattern(events: l, parameters: [])); try player?.start(atTime: CHHapticTimeImmediate) } catch { print("phone: haptics: \(error.localizedDescription)") } } }
}

/// Sensors (protocol/sen.h) in Android's units and directions: metres per second squared, as if the phone were pushed up by the table it lies on; the world's axes are east, north and up.
final class Motion {
    private let m = CMMotionManager(), q = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; q.qualityOfService = .userInteractive; return q }(), send: (Data) -> Void, g = 9.80665; private var on: Set<Int32> = [], every: [Int32: Int] = [:], last: [Int32: TimeInterval] = [:]
    init(_ s: @escaping (Data) -> Void) { send = s }
    private static let raw: Set<Int32> = [1, 2]
    private var north: Bool { CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical) }
    func list() -> Data { var l: [(Int32, Float, Float, Float)] = []; if m.isAccelerometerAvailable { l.append((1, 78.5, 0.0024, 0.15)) }; if m.isGyroAvailable { l.append((2, 34.9, 0.001, 0.8)) }; if m.isDeviceMotionAvailable { l += [(257, 19.7, 0.0024, 1), (258, 78.5, 0.0024, 1), (262, 1, 0.0001, 1)]; if north { l += [(6, 4900, 0.15, 0.5), (256, 360, 0.01, 1), (259, 1, 0.0001, 1)] } }
        return l.reduce(into: Data()) { d, x in d.put(UInt32(x.0)); d.put(x.1); d.put(x.2); d.put(x.3); d.put(UInt32(10000)); d.put(UInt32(200000)) } }
    func order(_ op: UInt32, _ type: Int32, _ period: Int) { q.addOperation { [self] in switch op { case 2: on.insert(type); if period > 0 { every[type] = period }; case 3: on.remove(type); case 4: if period > 0 { every[type] = period }; case 5: on = []; every = [:]; default: return }; run() } }
    private func pace(_ t: Set<Int32>) -> TimeInterval { max(0.02, Double(t.compactMap { every[$0] ?? 60000 }.min() ?? 60000) / 1_000_000) }
    private func run() {
        if on.contains(1), m.isAccelerometerAvailable { m.accelerometerUpdateInterval = pace([1]); if !m.isAccelerometerActive { m.startAccelerometerUpdates(to: q) { [weak self] d, _ in if let self, let a = d?.acceleration { self.say(1, [-a.x * self.g, -a.y * self.g, -a.z * self.g]) } } } } else { m.stopAccelerometerUpdates() }
        if on.contains(2), m.isGyroAvailable { m.gyroUpdateInterval = pace([2]); if !m.isGyroActive { m.startGyroUpdates(to: q) { [weak self] d, _ in if let r = d?.rotationRate { self?.say(2, [r.x, r.y, r.z]) } } } } else { m.stopGyroUpdates() }
        let rest = on.subtracting(Motion.raw), world = !rest.isDisjoint(with: [6, 256, 259]) && north; guard !rest.isEmpty, m.isDeviceMotionAvailable else { m.stopDeviceMotionUpdates(); return }; m.deviceMotionUpdateInterval = pace(rest); let frame: CMAttitudeReferenceFrame = world ? .xMagneticNorthZVertical : .xArbitraryZVertical
        if !m.isDeviceMotionActive || m.attitudeReferenceFrame != frame { m.stopDeviceMotionUpdates(); m.startDeviceMotionUpdates(using: frame, to: q) { [weak self] d, _ in if let d { self?.whole(d) } } } }
    private func whole(_ d: CMDeviceMotion) {
        let a = d.gravity, u = d.userAcceleration; say(257, [-a.x * g, -a.y * g, -a.z * g]); say(258, [-u.x * g, -u.y * g, -u.z * g])
        // iOS' world has north, west and up for its axes: a quarter turn about the vertical makes east, north and up of them
        let p = d.attitude.quaternion, s = 0.5.squareRoot(); var x = s * (p.x - p.y), y = s * (p.y + p.x), z = s * (p.z + p.w), w = s * (p.w - p.z); if w < 0 { (x, y, z, w) = (-x, -y, -z, -w) }
        say(262, [x, y, z, w]); guard on.contains(6) || on.contains(256) || on.contains(259) else { return }; say(259, [x, y, z, w]); let f = d.magneticField; if f.accuracy != .uncalibrated { say(6, [f.field.x, f.field.y, f.field.z]) }
        let r1 = 2 * (x * y - z * w), r4 = 1 - 2 * (x * x + z * z), r6 = 2 * (x * z - y * w), r7 = 2 * (y * z + x * w), r8 = 1 - 2 * (x * x + y * y), k = 180 / Double.pi; var az = atan2(r1, r4) * k; if az < 0 { az += 360 }; say(256, [az, asin(max(-1, min(1, -r7))) * k, atan2(-r6, r8) * k]) }
    private func say(_ t: Int32, _ v: [Double]) { guard on.contains(t) else { return }; let now = ProcessInfo.processInfo.systemUptime; if !Motion.raw.contains(t) { let e = Double(every[t] ?? 60000) / 1_000_000; if now - (last[t] ?? 0) < e * 0.8 { return }; last[t] = now }
        var d = Data(capacity: 48); d.put(UInt32(t)); d.put(UInt32(3)); d.put(UInt32(0)); d.put(UInt32(0)); d.put(UInt32(v.count)); for i in 0 ..< 6 { d.put(i < v.count ? Float(v[i]) : 0) }; d.put(UInt32(0)); send(d) }
}

/// HarmonyOS' brightness and the phone's are one: what is changed in one changes the other. When the app goes, the phone has its own back.
final class Light {
    var say: ((Int) -> Void)?; private var own: CGFloat?, told = -1, ready = false, away = false, seen: Any?
    /// HarmonyOS' desktop is there: before that it sets what it likes.
    func start() { DispatchQueue.main.async { [self] in guard seen == nil, UserDefaults.standard.object(forKey: "light") == nil || UserDefaults.standard.bool(forKey: "light") else { return }; own = UIScreen.main.brightness; seen = NotificationCenter.default.addObserver(forName: UIScreen.brightnessDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.tell() }; tell(); DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.ready = true } } }
    private func tell() { guard !away else { return }; let v = max(1, min(255, Int((UIScreen.main.brightness * 255).rounded()))); if abs(v - told) > 1 { told = v; own = UIScreen.main.brightness; say?(v) } }
    func harmony(_ v: Int) { DispatchQueue.main.async { [self] in guard ready, v > 0, v < 256, abs(v - told) > 1 else { return }; told = v; UIScreen.main.brightness = CGFloat(v) / 255 } }
    func rest(_ on: Bool) { DispatchQueue.main.async { [self] in guard ready, let own else { return }; if on { away = true; UIScreen.main.brightness = own } else if away { let now = UIScreen.main.brightness; if abs(now - own) < 0.01, told > 0 { UIScreen.main.brightness = CGFloat(told) / 255 }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.away = false; self.tell() } } } }
}

/// The microphone for one stream. Silence until there is something: HarmonyOS must not wait while iOS asks the user.
final class Ear {
    private static let lock = NSLock(); private static var many = 0
    private let engine = AVAudioEngine(), rate: Double, ch, kind: Int, send: (Data) -> Void, q = DispatchQueue(label: "microphone", qos: .userInteractive); private var hush: DispatchSourceTimer?, over = false, real = false
    init(rate: Double, channels: Int, kind: Int, _ s: @escaping (Data) -> Void) { self.rate = rate; ch = max(1, min(8, channels)); self.kind = kind; send = s }
    private var bytes: Int { [1: 2, 2: 4, 3: 3, 4: 4][kind] ?? 2 }
    func start() { q.async { [self] in guard !over else { return }; let z = DispatchSource.makeTimerSource(queue: q), n = Int(rate / 50) * ch * bytes; z.schedule(deadline: .now(), repeating: 0.02); z.setEventHandler { [weak self] in self?.send(Data(count: n)) }; z.resume(); hush = z; AVAudioSession.sharedInstance().requestRecordPermission { ok in self.q.async { if ok { self.listen() } else { print("phone: the microphone is not allowed") } } } } }
    private func listen() {
        guard !over else { return }; let s = AVAudioSession.sharedInstance(); do { try s.setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP]); try s.setActive(true) } catch { print("phone: microphone: \(error.localizedDescription)"); return }; Ear.lock.lock(); Ear.many += 1; Ear.lock.unlock(); real = true
        let i = engine.inputNode, f = i.outputFormat(forBus: 0); guard f.sampleRate > 0, f.channelCount > 0, let o = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false), let c = AVAudioConverter(from: f, to: o) else { print("phone: no microphone"); return }
        i.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, _ in guard let self, let r = AVAudioPCMBuffer(pcmFormat: o, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * self.rate / f.sampleRate) + 64) else { return }; var given = false; var e: NSError?; c.convert(to: r, error: &e) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return b }; if e == nil, r.frameLength > 0 { let d = self.pack(r); self.q.async { if !self.over { self.hush?.cancel(); self.hush = nil; self.send(d) } } } }
        do { engine.prepare(); try engine.start() } catch { print("phone: microphone: \(error.localizedDescription)") } }
    private func pack(_ b: AVAudioPCMBuffer) -> Data { let p = b.floatChannelData![0], n = Int(b.frameLength); var d = Data(count: n * ch * bytes); d.withUnsafeMutableBytes { r in var at = 0; for i in 0 ..< n { let v = max(-1, min(1, p[i])); for _ in 0 ..< ch { switch kind { case 2: r.storeBytes(of: v, toByteOffset: at, as: Float.self); case 3: let x = Int32(v * 8388607); r[at] = UInt8(truncatingIfNeeded: x); r[at + 1] = UInt8(truncatingIfNeeded: x >> 8); r[at + 2] = UInt8(truncatingIfNeeded: x >> 16); case 4: r.storeBytes(of: Int32(Double(v) * 2147483647), toByteOffset: at, as: Int32.self); default: r.storeBytes(of: Int16(v * 32767), toByteOffset: at, as: Int16.self) }; at += bytes } } }; return d }
    func stop() { q.async { [self] in over = true; hush?.cancel(); hush = nil; guard real else { return }; engine.inputNode.removeTap(onBus: 0); engine.stop(); Ear.lock.lock(); Ear.many -= 1; let none = Ear.many == 0; Ear.lock.unlock(); if none { try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers]) } } }
}
