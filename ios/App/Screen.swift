// The machine's screen: QEMU gives it as a VNC server on a unix socket, only what has changed since the last time. The fingers go back over the control line, not over VNC, which knows one pointer only.
import MetalKit
import SwiftUI
import UIKit

/// A small VNC client: raw pictures in QEMU's own form. The bytes come as HarmonyOS has drawn them, red first (ios/guest/screen.cc).
final class Screen {
    private(set) var width = 0, height = 0, pixels: UnsafeMutableRawPointer?; let lock = NSLock(); var dirty = false; private(set) var updates = 0
    func connect(_ w: Wire) throws {
        let no = Trouble(t("QEMU does not show the screen.", "QEMU没有提供画面。")); guard w.read(12) != nil else { throw no }; w.send(Data("RFB 003.008\n".utf8)); guard let n = w.read(1), n[0] > 0, w.read(Int(n[0])) != nil else { throw no }; w.send(Data([1])); guard let r = w.read(4), r.u32(0) == 0 else { throw no }; w.send(Data([1])); guard let i = w.read(24), let _ = w.read(Int(i.be32(20))) else { throw no }
        size(Int(i.be16(0)), Int(i.be16(2)))
        w.send(Data([0, 0, 0, 0, 32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 16, 8, 0, 0, 0, 0])); w.send(Data([2, 0, 0, 2, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0x21])) // 32 bits, the lowest byte first; raw, and the size may change
        let th = Thread { self.ask(w, false); while self.next(w) {} }; th.qualityOfService = .userInteractive; th.name = "screen"; th.start()
    }
    /// A picture of Droidmony's own engine.
    func show(_ p: UnsafePointer<UInt8>, _ w: Int, _ h: Int, _ row: Int) { size(w, h); lock.lock(); if let q = pixels { if row == w * 4 { memcpy(q, p, row * h) } else { for y in 0 ..< h { memcpy(q + y * w * 4, p + y * row, w * 4) } } }; dirty = true; updates += 1; lock.unlock() }
    private func size(_ w: Int, _ h: Int) { lock.lock(); defer { lock.unlock() }; if w == width, h == height { return }; pixels?.deallocate(); width = w; height = h; pixels = .allocate(byteCount: max(4, w * h * 4), alignment: 16384); memset(pixels!, 0, w * h * 4); dirty = true }
    private func ask(_ w: Wire, _ more: Bool) { w.send(Data([3, more ? 1 : 0, 0, 0, 0, 0, UInt8(width >> 8), UInt8(width & 255), UInt8(height >> 8), UInt8(height & 255)])) }
    private func next(_ w: Wire) -> Bool {
        guard let k = w.read(1) else { return false }
        switch k[0] {
        case 0: guard let h = w.read(3) else { return false }; var all = true
            for _ in 0 ..< h.be16(1) { guard let r = w.read(12) else { return false }; let x = Int(r.be16(0)), y = Int(r.be16(2)), rw = Int(r.be16(4)), rh = Int(r.be16(6)); let e = Int32(bitPattern: r.be32(8)); if e == -223 { size(rw, rh); all = false; continue }; guard e == 0, x + rw <= width, y + rh <= height, let p = pixels else { return false }
                if x == 0, rw == width { guard w.read(p + y * width * 4, rw * rh * 4) else { return false } } else { for l in y ..< y + rh { guard w.read(p + (l * width + x) * 4, rw * 4) else { return false } } } }
            lock.lock(); dirty = true; updates += 1; lock.unlock(); ask(w, all)
        case 1: guard let h = w.read(5), w.read(Int(h.be16(3)) * 6) != nil else { return false }
        case 2: break
        case 3: guard let h = w.read(7), w.read(Int(h.be32(3))) != nil else { return false }
        default: return false }
        return true
    }
}
private extension Data { func be16(_ o: Int) -> UInt16 { UInt16(self[startIndex + o]) << 8 | UInt16(self[startIndex + o + 1]) }; func be32(_ o: Int) -> UInt32 { UInt32(be16(o)) << 16 | UInt32(be16(o + 2)) } }

/// Shows the picture and takes fingers and keys.
final class ScreenView: MTKView, MTKViewDelegate, UIKeyInput {
    private let machine: Machine; private let queue: MTLCommandQueue, pipe: MTLRenderPipelineState; private var texture: MTLTexture?; private var fingers: [UITouch: Int] = [:]; private var three: [UITouch: CGPoint] = [:], taken = false; var menu: () -> Void = {}
    init?(_ m: Machine) {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }; machine = m; queue = q
        let s = """
        #include <metal_stdlib>
        using namespace metal; struct V { float4 p [[position]]; float2 t; };
        vertex V v(uint i [[vertex_id]], constant float2 &s [[buffer(0)]]) { float2 c = float2(i & 1, i >> 1); return { float4((c * 2 - 1) * s * float2(1, -1), 0, 1), c }; }
        fragment float4 f(V i [[stage_in]], texture2d<float> x [[texture(0)]]) { constexpr sampler a(filter::linear); return float4(x.sample(a, i.t).rgb, 1); }
        """
        let p = MTLRenderPipelineDescriptor(); guard let l = try? d.makeLibrary(source: s, options: nil) else { return nil }; p.vertexFunction = l.makeFunction(name: "v"); p.fragmentFunction = l.makeFunction(name: "f"); p.colorAttachments[0].pixelFormat = .bgra8Unorm; guard let r = try? d.makeRenderPipelineState(descriptor: p) else { return nil }; pipe = r
        super.init(frame: .zero, device: d); colorPixelFormat = .bgra8Unorm; clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); delegate = self; isMultipleTouchEnabled = true; preferredFramesPerSecond = 60; isOpaque = true
    }
    required init(coder: NSCoder) { fatalError() }
    /// Where the picture lies in the view: as large as possible, never out of shape.
    private var place: CGRect { let w = CGFloat(machine.width), h = CGFloat(machine.height), k = min(bounds.width / w, bounds.height / h); return CGRect(x: (bounds.width - w * k) / 2, y: (bounds.height - h * k) / 2, width: w * k, height: h * k) }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { machine.screen.lock.lock(); machine.screen.dirty = true; machine.screen.lock.unlock() }
    func draw(in view: MTKView) {
        let s = machine.screen; s.lock.lock(); guard s.dirty, let p = s.pixels, s.width > 0 else { s.lock.unlock(); return }
        if texture?.width != s.width || texture?.height != s.height { let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: s.width, height: s.height, mipmapped: false); t.usage = .shaderRead; texture = device?.makeTexture(descriptor: t) }
        texture?.replace(region: MTLRegionMake2D(0, 0, s.width, s.height), mipmapLevel: 0, withBytes: p, bytesPerRow: s.width * 4); s.dirty = false; s.lock.unlock()
        guard let t = texture, bounds.width > 0, let d = currentDrawable, let r = currentRenderPassDescriptor, let b = queue.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: r) else { return }
        var k = SIMD2<Float>(Float(place.width / bounds.width), Float(place.height / bounds.height)); e.setRenderPipelineState(pipe); e.setVertexBytes(&k, length: 8, index: 0); e.setFragmentTexture(t, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding(); b.present(d); b.commit()
    }

    // ---- fingers ----  three from the top open Droidmony's menu; HarmonyOS no longer has them then
    private func point(_ t: UITouch) -> CGPoint { let q = t.location(in: self), r = place; return CGPoint(x: (q.x - r.minX) / r.width * CGFloat(machine.width), y: (q.y - r.minY) / r.height * CGFloat(machine.height)) }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts { three[t] = t.location(in: self); guard !taken, let s = (0 ..< 10).first(where: { k in !fingers.values.contains(k) }) else { continue }; fingers[t] = s; machine.finger(s, point(t)) } }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) {
        if !taken, three.count == 3, three.allSatisfy({ $0.value.y < bounds.height * 0.3 && $0.key.location(in: self).y - $0.value.y > 60 }) { taken = true; for (_, s) in fingers { machine.finger(s, nil) }; fingers = [:]; UIImpactFeedbackGenerator(style: .medium).impactOccurred(); menu() }
        for t in ts { if let s = fingers[t] { machine.finger(s, point(t)) } } }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts { three[t] = nil; if let s = fingers.removeValue(forKey: t) { machine.finger(s, nil) } }; if three.isEmpty { taken = false } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { touchesEnded(ts, with: e) }

    // ---- keys ----  the keyboard of the phone for Latin letters (HarmonyOS has one of its own for everything), and real keyboards
    override var canBecomeFirstResponder: Bool { true }
    var typing = false { didSet { reloadInputViews() } }; private let none = UIView(); override var inputView: UIView? { typing ? nil : none }
    var hasText: Bool { true }; var autocorrectionType: UITextAutocorrectionType = .no; var autocapitalizationType: UITextAutocapitalizationType = .none; var keyboardType: UIKeyboardType = .asciiCapable
    func insertText(_ s: String) { for c in s { guard let (k, up) = Keys.of(c) else { continue }; if up { machine.key(42, true) }; machine.key(k, true); machine.key(k, false); if up { machine.key(42, false) } } }
    func deleteBackward() { machine.key(14, true); machine.key(14, false) }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) { if !keys(p, true) { super.pressesBegan(p, with: e) } }
    override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { if !keys(p, false) { super.pressesEnded(p, with: e) } }
    override func pressesCancelled(_ p: Set<UIPress>, with e: UIPressesEvent?) { _ = keys(p, false) }
    private func keys(_ ps: Set<UIPress>, _ on: Bool) -> Bool { var all = true; for p in ps { if let k = p.key, let c = Keys.hid[Int(k.keyCode.rawValue)] { machine.key(c, on) } else { all = false } }; return all }
}

enum Keys {
    /// The numbers of USB keyboards -> the kernel's.
    static let hid: [Int: Int] = { var m: [Int: Int] = [:]; for (i, c) in [30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 28, 1, 14, 15, 57, 12, 13, 26, 27, 43, 43, 39, 40, 41, 51, 52, 53, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 87, 88, 99, 70, 119, 110, 102, 104, 111, 107, 109, 106, 105, 108, 103].enumerated() { m[4 + i] = c }; for (i, c) in [29, 42, 56, 125, 97, 54, 100, 126].enumerated() { m[224 + i] = c }; return m }()
    private static let table: [Character: (Int, Bool)] = { var m: [Character: (Int, Bool)] = [" ": (57, false), "\n": (28, false), "\t": (15, false)]; for (plain, up, codes) in [("1234567890-=", "!@#$%^&*()_+", Array(2...13)), ("qwertyuiop[]", "QWERTYUIOP{}", Array(16...27)), ("asdfghjkl;'`", "ASDFGHJKL:\"~", Array(30...41)), ("\\zxcvbnm,./", "|ZXCVBNM<>?", Array(43...53))] { for (i, c) in plain.enumerated() { m[c] = (codes[i], false) }; for (i, c) in up.enumerated() { m[c] = (codes[i], true) } }; return m }()
    static func of(_ c: Character) -> (Int, Bool)? { table[c] }
}

struct ScreenBox: UIViewRepresentable {
    let machine: Machine; @Binding var typing: Bool; let menu: () -> Void
    func makeUIView(context: Context) -> UIView { guard let v = ScreenView(machine) else { return UIView() }; v.menu = menu; DispatchQueue.main.async { v.becomeFirstResponder() }; return v }
    func updateUIView(_ u: UIView, context: Context) { guard let v = u as? ScreenView else { return }; v.menu = menu; if v.typing != typing { v.typing = typing; v.becomeFirstResponder() } }
}
