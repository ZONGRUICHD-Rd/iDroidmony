// The machine's screen. Droidmony's own engine tells which of HarmonyOS' pictures lie where, and the phone's graphics chip puts them together straight on the panel (Compose.swift), from a thread of its own: neither the machine's processors nor
// the app's main thread have to do with it. QEMU gives the screen as a VNC server on a unix socket, only what has changed since the last time. The fingers go back over the control line, not over VNC, which knows one pointer only.
import Metal
import QuartzCore
import SwiftUI
import UIKit

final class Screen {
    private(set) var width = 0, height = 0, pixels: UnsafeMutableRawPointer?; private let lock = NSCondition(), drawing = NSLock()
    // what is to be shown: the engine's latest list, or `pixels`
    private var layers: [DmLayer] = [], size = (w: 0, h: 0), frame: UInt64 = 0, listed = false, new = false
    // for the log: how many lists have come, and how long the chip was busy with those that are done
    private var came = 0, chip = 0.0, done = 0
    /// What was given to the chip last (behind `drawing`).
    private var latest: MTLCommandBuffer?
    // where to
    private var panel: CAMetalLayer?, rests = false, going = false; private let device = MTLCreateSystemDefaultDevice()
    /// The shortest time one picture stays: so they come evenly, though HarmonyOS is done with one sooner and with another later.
    var stay = 0.0
    /// Tells the engine what is on the screen, so that HarmonyOS gets its other pictures back (dm_shown).
    var shown: ((UInt64, Int32) -> Void)?; private var reading: [UInt64: Int] = [:], taken: UInt64 = 0, asking = 0.0 /* since when the panel has nothing to draw on; 0: it has */, told: (UInt64, Int32) = (0, 0)

    /// A list of Droidmony's own engine.
    func show(_ n: UInt64, _ l: UnsafeBufferPointer<DmLayer>, _ w: Int, _ h: Int) { let a = Array(l); lock.lock(); frame = n; layers = a; size = (w, h); listed = true; new = true; came += 1; lock.signal(); let slow = asking > 0; lock.unlock(); if slow { report() } }
    /// The engine's number of the latest list.
    var number: UInt64 { lock.lock(); defer { lock.unlock() }; return frame }
    /// Where the pictures go from now on.
    func attach(_ p: CAMetalLayer) { lock.lock(); panel = p; new = true; let first = !going; going = true; lock.signal(); lock.unlock(); if first { let t = Thread { self.run() }; t.name = "screen"; t.qualityOfService = .userInteractive; t.start() } }
    /// iOS ends an app that uses the graphics chip in the background. When this returns, nothing is under way.
    func rest(_ on: Bool) { drawing.lock(); lock.lock(); rests = on; new = true; lock.signal(); lock.unlock(); if on { latest?.waitUntilCompleted(); latest = nil }; drawing.unlock() }

    private func run() {
        guard let device, let queue = device.makeCommandQueue(), let c = Composer(device, .bgra8Unorm) else { print("screen: no Metal"); return }; var turn = 0, copies: [MTLTexture?] = [nil, nil, nil], count = 0, short = 0, long = 0, last = 0.0, waited = 0.0, since = CACurrentMediaTime()
        while true { autoreleasepool {
            lock.lock(); while !new { lock.wait() }; new = false; let p = rests ? nil : panel, asked = CACurrentMediaTime(); asking = p == nil ? 0 : asked; lock.unlock()
            let d = p?.nextDrawable(); waited += CACurrentMediaTime() - asked // waits while the panel still has enough: what has come in the meantime is shown at once then
            drawing.lock(); defer { drawing.unlock() }; lock.lock(); new = false; asking = 0; let away = rests, list = listed, n = frame, ls = layers, s = list ? size : (w: width, h: height); if list { taken = n }; var t: MTLTexture?
            if !list, !away, d != nil, let q = pixels, s.w > 0 { turn = (turn + 1) % 3; if copies[turn]?.width != s.w || copies[turn]?.height != s.h { let m = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: s.w, height: s.h, mipmapped: false); m.usage = .shaderRead; copies[turn] = device.makeTexture(descriptor: m) }; t = copies[turn]; t?.replace(region: MTLRegionMake2D(0, 0, s.w, s.h), mipmapLevel: 0, withBytes: q, bytesPerRow: s.w * 4) }
            lock.unlock(); report(); guard !away, let d, s.w > 0, s.h > 0, list || t != nil else { if !away, p != nil, d == nil { again() }; return }
            let r = MTLRenderPassDescriptor(), a = r.colorAttachments[0]!; a.texture = d.texture; a.loadAction = .clear; a.storeAction = .store; a.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); guard let b = queue.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: r) else { return }
            let target = MTLSize(width: d.texture.width, height: d.texture.height, depth: 1), tw = Float(target.width) / Float(s.w), th = Float(target.height) / Float(s.h), f = SIMD2(min(tw, th) / tw, min(tw, th) / th) // as large as possible, never out of shape
            if list { c.draw(ls, s.w, s.h, e, target: target, scale: f) } else if let t { c.draw(t, e, target: target, scale: f) }; e.endEncoding()
            if list { lock.lock(); reading[n, default: 0] += 1; lock.unlock(); b.addCompletedHandler { [self] b in lock.lock(); chip += b.gpuEndTime - b.gpuStartTime; done += 1; reading[n]! -= 1; if reading[n] == 0 { reading[n] = nil }; lock.unlock(); report() } }
            #if targetEnvironment(simulator)
            b.present(d)
            #else
            if stay > 0 { b.present(d, afterMinimumDuration: stay) } else { b.present(d) }
            #endif
            b.commit(); latest = b // only rest() has to wait for it: here the next picture would be late
            // for the log: how even it is
            let now = CACurrentMediaTime(), gap = now - last; last = now; count += 1; if gap > 0.025, gap < 0.2 { if gap < 0.05 { short += 1 } else { long += 1 } }; if now - since > 10 { lock.lock(); let (k, g, m) = (came, chip, done); came = 0; chip = 0; done = 0; lock.unlock()
                if count > 20 { let s = now - since; print(String(format: "screen: %.0f pictures in a second of %.0f that came, %d after 25 ms or more, %d after 50 or more; waited %.1f ms for the panel, the chip took %.1f ms each; %d copied, %.0f MB/s", Double(count) / s, Double(k) / s, short, long, waited * 1000 / Double(count), g * 1000 / Double(max(1, m)), c.copies.n, Double(c.copies.bytes) / 1048576 / s) + ", heat \(ProcessInfo.processInfo.thermalState.rawValue)") }; c.copies = (0, 0); waited = 0; count = 0; short = 0; long = 0; since = now } } }
    }
    /// The panel gave nothing to draw on: once more, a little later.
    private func again() { DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.05) { [self] in lock.lock(); new = true; lock.signal(); lock.unlock() } }
    /// Frames before the one that was taken last are free, but for those the chip still reads. Where the panel makes the app wait, so are those that a later one has overtaken: they are never shown, and HarmonyOS would draw as slowly as the panel, which
    /// then stays slow because so little comes.
    private func report() { lock.lock(); defer { lock.unlock() }; guard taken > 0 else { return }; let low = reading.keys.min(), late = listed && asking > 0 && frame > taken && CACurrentMediaTime() - asking > 0.04, x: (UInt64, Int32) = low.map { ($0, 1) } ?? (late ? (frame - 1, 0) : (taken, listed ? 1 : 0)); if x.0 > told.0 || (x.0 == told.0 && x.1 < told.1) { told = x; shown?(x.0, x.1) } }

    func connect(_ w: Wire) throws {
        let no = Trouble(t("QEMU does not show the screen.", "QEMU没有提供画面。")); guard w.read(12) != nil else { throw no }; w.send(Data("RFB 003.008\n".utf8)); guard let n = w.read(1), n[0] > 0, w.read(Int(n[0])) != nil else { throw no }; w.send(Data([1])); guard let r = w.read(4), r.u32(0) == 0 else { throw no }; w.send(Data([1])); guard let i = w.read(24), let _ = w.read(Int(i.be32(20))) else { throw no }
        size(Int(i.be16(0)), Int(i.be16(2)))
        w.send(Data([0, 0, 0, 0, 32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 16, 8, 0, 0, 0, 0])); w.send(Data([2, 0, 0, 2, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0x21])) // 32 bits, the lowest byte first; raw, and the size may change
        let th = Thread { self.ask(w, false); while self.next(w) {} }; th.qualityOfService = .userInteractive; th.name = "screen"; th.start()
    }
    /// A picture of Droidmony's own engine where the machine has put it together itself.
    func show(_ p: UnsafePointer<UInt8>, _ w: Int, _ h: Int, _ row: Int) { size(w, h); lock.lock(); if let q = pixels { if row == w * 4 { memcpy(q, p, row * h) } else { for y in 0 ..< h { memcpy(q + y * w * 4, p + y * row, w * 4) } } }; frame &+= 1; listed = false; new = true; lock.signal(); lock.unlock() }
    private func size(_ w: Int, _ h: Int) { lock.lock(); defer { lock.unlock() }; if w == width, h == height { return }; pixels?.deallocate(); width = w; height = h; pixels = .allocate(byteCount: max(4, w * h * 4), alignment: 16384); memset(pixels!, 0, w * h * 4) }
    private func ask(_ w: Wire, _ more: Bool) { w.send(Data([3, more ? 1 : 0, 0, 0, 0, 0, UInt8(width >> 8), UInt8(width & 255), UInt8(height >> 8), UInt8(height & 255)])) }
    private func next(_ w: Wire) -> Bool {
        guard let k = w.read(1) else { return false }
        switch k[0] {
        case 0: guard let h = w.read(3) else { return false }; var all = true
            for _ in 0 ..< h.be16(1) { guard let r = w.read(12) else { return false }; let x = Int(r.be16(0)), y = Int(r.be16(2)), rw = Int(r.be16(4)), rh = Int(r.be16(6)); let e = Int32(bitPattern: r.be32(8)); if e == -223 { size(rw, rh); all = false; continue }; guard e == 0, x + rw <= width, y + rh <= height, let p = pixels else { return false }
                if x == 0, rw == width { guard w.read(p + y * width * 4, rw * rh * 4) else { return false } } else { for l in y ..< y + rh { guard w.read(p + (l * width + x) * 4, rw * 4) else { return false } } } }
            lock.lock(); frame &+= 1; listed = false; new = true; lock.signal(); lock.unlock(); ask(w, all)
        case 1: guard let h = w.read(5), w.read(Int(h.be16(3)) * 6) != nil else { return false }
        case 2: break
        case 3: guard let h = w.read(7), w.read(Int(h.be32(3))) != nil else { return false }
        default: return false }
        return true
    }
}
private extension Data { func be16(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) << 8 | UInt16(self[startIndex + o + 1]) }; func be32(_ o: Int) -> UInt32 { UInt32(be16(o)) << 16 | UInt32(be16(o + 2)) } }

/// The link holds what it calls, and must not hold the view.
private final class Asks { weak var v: ScreenView?; init(_ v: ScreenView) { self.v = v }; @objc func step(_ l: CADisplayLink) { if let v { v.step(l) } else { l.invalidate() } } }

/// Shows the picture and takes fingers and keys.
final class ScreenView: UIView, UIKeyInput {
    private let machine: Machine; private var fingers: [UITouch: Int] = [:]; private var three: [UITouch: CGPoint] = [:], taken = false; var menu: () -> Void = {}
    override class var layerClass: AnyClass { CAMetalLayer.self }
    init(_ m: Machine) { machine = m; super.init(frame: .zero); let l = layer as! CAMetalLayer; l.device = MTLCreateSystemDefaultDevice(); l.pixelFormat = .bgra8Unorm; l.framebufferOnly = true; l.maximumDrawableCount = 3; l.isOpaque = true; l.backgroundColor = UIColor.black.cgColor; isMultipleTouchEnabled = true; isOpaque = true; listen() }
    required init(coder: NSCoder) { fatalError() }
    /// Where the picture lies in the view: as large as possible, never out of shape.
    private var place: CGRect { let w = CGFloat(machine.width), h = CGFloat(machine.height), k = min(bounds.width / w, bounds.height / h); return CGRect(x: (bounds.width - w * k) / 2, y: (bounds.height - h * k) / 2, width: w * k, height: h * k) }
    override func layoutSubviews() { super.layoutSubviews(); lay() }
    override func didMoveToWindow() { super.didMoveToWindow(); lay(); beat() }
    // A panel of 120 pictures a second goes down to 60 and less by itself where nobody asks for more: this asks, as long as HarmonyOS sends pictures. For 60 and 30 as well: else the panel follows the pictures, the pictures wait for the panel, and both stay at 10 to 20.
    private var link: CADisplayLink?, seen: UInt64 = 0, still = 0.0, fast = false
    private func beat() { link?.invalidate(); link = nil; guard let w = window, w.screen.maximumFramesPerSecond > 60 else { return }; let l = CADisplayLink(target: Asks(self), selector: #selector(Asks.step(_:))); fast = false; still = 0; l.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30); l.add(to: .main, forMode: .common); link = l }
    fileprivate func step(_ l: CADisplayLink) { let n = machine.screen.number; if n != seen { seen = n; still = l.timestamp }; let f = l.timestamp - still < 0.5; guard f != fast else { return }; fast = f; let most = Float(Settings.fps); l.preferredFrameRateRange = f ? CAFrameRateRange(minimum: most > 60 ? 80 : most, maximum: most, preferred: most) : CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30) }
    private func lay() { guard bounds.width > 0, bounds.height > 0, let w = window else { return }; let l = layer as! CAMetalLayer, k = w.screen.nativeScale; l.contentsScale = k; l.drawableSize = CGSize(width: (bounds.width * k).rounded(), height: (bounds.height * k).rounded()); machine.screen.attach(l) }

    // ---- fingers ----  three from the top open Droidmony's menu; HarmonyOS no longer has them then
    private func point(_ t: UITouch) -> CGPoint { inside(t.location(in: self)) }
    private func inside(_ q: CGPoint) -> CGPoint { let r = place; guard r.width > 0, r.height > 0 else { return .zero }; return CGPoint(x: (q.x - r.minX) / r.width * CGFloat(machine.width), y: (q.y - r.minY) / r.height * CGFloat(machine.height)) }
    /// The screen is a touchpad, for a computer's HarmonyOS.
    var pads = false { didSet { if pads != oldValue { for (_, s) in fingers { machine.finger(s, nil) }; fingers = [:]; pad.cancel(); if pads { machine.say("M 1 0"); machine.say("M -1 0") /* HarmonyOS shows the pointer */ } } } }
    private lazy var pointer = Pointer(machine); private lazy var pad = Pad(pointer) { [unowned self] in CGFloat(machine.width) / max(1, place.width) }
    /// A mouse, where iOS tells of one: over the picture, with its buttons, and its wheel.
    private func listen() { let h = UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))), w = UIPanGestureRecognizer(target: self, action: #selector(turn(_:))); w.allowedScrollTypesMask = .all; w.allowedTouchTypes = []; addGestureRecognizer(h); addGestureRecognizer(w); addInteraction(UIPointerInteraction(delegate: self)) }
    @objc private func hover(_ g: UIHoverGestureRecognizer) { if machine.lies, g.state == .began || g.state == .changed { pointer.go(inside(g.location(in: self))) } }
    @objc private func turn(_ g: UIPanGestureRecognizer) { guard machine.lies else { return }; let d = g.translation(in: self); g.setTranslation(.zero, in: self); pointer.wheel(CGPoint(x: d.x * 3, y: d.y * 3)) }
    private func mouse(_ ts: Set<UITouch>, _ e: UIEvent?, _ up: Bool) -> Set<UITouch> { let m = machine.lies ? ts.filter { $0.type == .indirectPointer } : []; if let t = m.first { pointer.go(point(t)); let b = e?.buttonMask.rawValue ?? 0; pointer.buttons(up ? 0 : b & 7 == 0 ? 1 : b & 7) }; return m.isEmpty ? ts : ts.subtracting(m) }

    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) { let ts = mouse(ts, e, false); if pads, !taken { pad.down(ts, self) }
        for t in ts { three[t] = t.location(in: self); guard !taken, !pads, let s = (0 ..< 10).first(where: { k in !fingers.values.contains(k) }) else { continue }; fingers[t] = s; machine.finger(s, point(t)) } }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) {
        let ts = mouse(ts, e, false); if !taken, three.count == 3, three.allSatisfy({ $0.value.y < bounds.height * 0.3 && $0.key.location(in: self).y - $0.value.y > 60 }) { taken = true; for (_, s) in fingers { machine.finger(s, nil) }; fingers = [:]; if pads { pad.cancel() }; UIImpactFeedbackGenerator(style: .medium).impactOccurred(); menu() }
        if pads { if !taken { pad.move(ts, self) }; return }; for t in ts { if let s = fingers[t] { machine.finger(s, point(t)) } } }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { let ts = mouse(ts, e, true); if pads { pad.up(ts) }; for t in ts { three[t] = nil; if let s = fingers.removeValue(forKey: t) { machine.finger(s, nil) } }; if three.isEmpty { taken = false } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { if pads { pad.cancel() }; touchesEnded(ts, with: e) }

    // ---- keys ----  the keyboard of the phone for Latin letters (HarmonyOS has one of its own for everything), and real keyboards
    override var canBecomeFirstResponder: Bool { true }
    var wantActive = true
    var typing = false { didSet { reloadInputViews(); if typing { machine.key(0, true) /* the keyboard is there before the first key */ } } }; private let none = UIView(); override var inputView: UIView? { typing ? nil : none }
    var hasText: Bool { true }; var autocorrectionType: UITextAutocorrectionType = .no; var autocapitalizationType: UITextAutocapitalizationType = .none; var keyboardType: UIKeyboardType = .asciiCapable
    func insertText(_ s: String) { for c in s { guard let (k, up) = Keys.of(c) else { continue }; if up { machine.key(42, true) }; machine.key(k, true); machine.key(k, false); if up { machine.key(42, false) } } }
    func deleteBackward() { machine.key(14, true); machine.key(14, false) }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { if !keys(p, true) { super.pressesBegan(p, with: e) } }
    override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { if !keys(p, false) { super.pressesEnded(p, with: e) } }
    override func pressesCancelled(_ p: Set<UIPress>, with e: UIPressesEvent?) { _ = keys(p, false) }
    private func keys(_ ps: Set<UIPress>, _ on: Bool) -> Bool { var all = true; for p in ps { if let k = p.key, let c = Keys.hid[Int(k.keyCode.rawValue)] { machine.key(c, on) } else { all = false } }; return all }
}

/// HarmonyOS draws its own pointer: no second one over it.
extension ScreenView: UIPointerInteractionDelegate { func pointerInteraction(_ i: UIPointerInteraction, styleFor r: UIPointerRegion) -> UIPointerStyle? { machine.lies ? .hidden() : nil } }

enum Keys {
    /// The numbers of USB keyboards -> the kernel's.
    static let hid: [Int: Int] = { var m: [Int: Int] = [:]; for (i, c) in [30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 28, 1, 14, 15, 57, 12, 13, 26, 27, 43, 43, 39, 40, 41, 51, 52, 53, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 87, 88, 99, 70, 119, 110, 102, 104, 111, 107, 109, 106, 105, 108, 103].enumerated() { m[4 + i] = c }; for (i, c) in [29, 42, 56, 125, 97, 54, 100, 126].enumerated() { m[224 + i] = c }; return m }()
    private static let table: [Character: (Int, Bool)] = { var m: [Character: (Int, Bool)] = [" ": (57, false), "\n": (28, false), "\t": (15, false)]; for (plain, up, codes) in [("1234567890-=", "!@#$%^&*()_+", Array(2...13)), ("qwertyuiop[]", "QWERTYUIOP{}", Array(16...27)), ("asdfghjkl;'`", "ASDFGHJKL:\"~", Array(30...41)), ("\\zxcvbnm,./", "|ZXCVBNM<>?", Array(43...53))] { for (i, c) in plain.enumerated() { m[c] = (codes[i], false) }; for (i, c) in up.enumerated() { m[c] = (codes[i], true) } }; return m }()
    static func of(_ c: Character) -> (Int, Bool)? { table[c] }
}

struct ScreenBox: UIViewRepresentable {
    let machine: Machine; @Binding var typing: Bool; var pads = false; var active = true; let menu: () -> Void
    func makeUIView(context: Context) -> UIView { let v = ScreenView(machine); v.menu = menu; v.wantActive = active; DispatchQueue.main.async { if v.wantActive { v.becomeFirstResponder() } }; return v }
    func updateUIView(_ u: UIView, context: Context) {
        guard let v = u as? ScreenView else { return }
        v.menu = menu; v.pads = pads; v.wantActive = active
        if v.typing != typing { v.typing = typing; if active { v.becomeFirstResponder() } }
        if active, !v.isFirstResponder {
            DispatchQueue.main.async { if v.wantActive, v.window != nil, !v.isFirstResponder { v.becomeFirstResponder() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if v.wantActive, v.window != nil, !v.isFirstResponder { v.becomeFirstResponder() } }
        }
    }
}
