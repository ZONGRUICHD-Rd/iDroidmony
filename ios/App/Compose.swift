// Puts HarmonyOS' pictures together with the phone's graphics chip, right where they are shown and as large as the panel shows them. They lie in memory that the machine and the chip share (ios/engine/gpu.c), so no dot is copied.
// Without UIKit, so that a Mac can try it: ios/test/compose.swift
import Foundation
import Metal

final class Composer {
    /// The same in the program below.
    private struct One { var dst, crop, color: SIMD4<Float>; var screen, scale: SIMD2<Float>; var alpha: Float; var flags: UInt32; var texel: SIMD2<Float> }
    private struct Name: Hashable { let key: UInt64; let row, format: UInt32 }
    private let device: MTLDevice, pipe: MTLRenderPipelineState; private var known: [Name: (t: MTLTexture, last: Int)] = [:], turn = 0
    static let program = """
    #include <metal_stdlib>
    using namespace metal;
    struct One { float4 dst, crop, color; float2 screen, scale; float alpha; uint flags; float2 texel; };
    struct V { float4 p [[position]]; float2 t; };
    vertex V v(uint i [[vertex_id]], constant One &o [[buffer(0)]]) { float2 c = float2(i & 1, i >> 1), at = (o.dst.xy + c * o.dst.zw) / o.screen; switch (o.flags >> 4 & 3) { case 1: c = float2(c.y, 1 - c.x); break; case 2: c = 1 - c; break; case 3: c = float2(1 - c.y, c.x); break; } return { float4((at * 2 - 1) * o.scale * float2(1, -1), 0, 1), o.crop.xy + c * o.crop.zw }; }
    // colours are multiplied by their opacity; 1: a plain one, 2: opaque, 4: linear light (half floats), 16 and 32: quarter turns clockwise. What lies beside the part that is shown must not shine in.
    fragment float4 f(V i [[stage_in]], constant One &o [[buffer(0)]], texture2d<float> x [[texture(0)]]) {
        if (o.flags & 1) return o.color * o.alpha;
        constexpr sampler a(filter::linear, address::clamp_to_edge); float2 low = o.crop.xy + 0.5, high = max(low, o.crop.xy + o.crop.zw - 0.5); float4 c = x.sample(a, clamp(i.t, low, high) * o.texel);
        if (o.flags & 4) { c = saturate(c); c.rgb = select(1.055 * pow(max(c.rgb, 1e-9), 1 / 2.4) - 0.055, c.rgb * 12.92, c.rgb <= 0.0031308); }
        if (o.flags & 2) c.a = 1;
        return c * o.alpha;
    }
    """
    init?(_ d: MTLDevice, _ format: MTLPixelFormat) {
        device = d; let p = MTLRenderPipelineDescriptor(); do {
            let l = try d.makeLibrary(source: Composer.program, options: nil); p.vertexFunction = l.makeFunction(name: "v"); p.fragmentFunction = l.makeFunction(name: "f"); let c = p.colorAttachments[0]!; c.pixelFormat = format; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipe = try d.makeRenderPipelineState(descriptor: p) } catch { print("screen: \(error)"); return nil }
    }
    private static func form(_ f: UInt32) -> (MTLPixelFormat, Int) { switch f { case 3: return (.b5g6r5Unorm, 2); case 34: return (.rgb10a2Unorm, 4); case 39: return (.rgba16Float, 8); default: return (.rgba8Unorm, 4) } }
    /// A picture's memory as the chip sees it. Remembered for as long as it is used.
    private func texture(_ l: DmLayer) -> MTLTexture? {
        let n = Name(key: l.key, row: l.row, format: l.format); if let k = known[n] { known[n]!.last = turn; return k.t }; let (f, bytes) = Composer.form(l.format), row = Int(l.row); guard let at = l.at, row >= bytes, l.size >= row else { return nil }
        #if targetEnvironment(simulator)
        return copy(l, f, bytes) // its Metal can not look at memory
        #else
        guard row % device.minimumLinearTextureAlignment(for: f) == 0 else { Composer.complain("rows of \(l.row) bytes, format \(l.format): copied"); return copy(l, f, bytes) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: min(16384, row / bytes), height: min(16384, l.size / row), mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared
        guard let b = device.makeBuffer(bytesNoCopy: at, length: l.size, options: .storageModeShared), let t = b.makeTexture(descriptor: d, offset: 0, bytesPerRow: row) else { Composer.complain("no view of \(l.size) bytes: copied"); return copy(l, f, bytes) }; known[n] = (t, turn); return t
        #endif
    }
    /// For the log.
    var copies = (n: 0, bytes: 0)
    /// Where the chip can not read the picture where it lies: slower, but it is there.
    private func copy(_ l: DmLayer, _ f: MTLPixelFormat, _ bytes: Int) -> MTLTexture? { let w = min(16384, Int(l.row) / bytes), h = min(16384, l.size / Int(l.row)), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); d.usage = .shaderRead; let t = device.makeTexture(descriptor: d); copies.n += 1; copies.bytes += h * Int(l.row); t?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: l.at, bytesPerRow: Int(l.row)); return t }
    private static var said = 0; private static func complain(_ s: String) { if said < 20 { said += 1; print("screen: \(s)") } }

    /// One picture that fills the screen, from where the processors have put it together.
    func draw(_ t: MTLTexture, _ e: MTLRenderCommandEncoder, target: MTLSize, scale: SIMD2<Float>) { let s = SIMD4(0, 0, Float(t.width), Float(t.height)); var o = One(dst: s, crop: s, color: .zero, screen: SIMD2(s.z, s.w), scale: scale, alpha: 1, flags: 2, texel: SIMD2(1 / s.z, 1 / s.w)); e.setRenderPipelineState(pipe); e.setFragmentTexture(t, index: 0); e.setVertexBytes(&o, length: MemoryLayout<One>.stride, index: 0); e.setFragmentBytes(&o, length: MemoryLayout<One>.stride, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4) }

    /// `scale`: how much of the target the screen of width x height takes up in either direction, in its middle.
    func draw(_ ls: [DmLayer], _ width: Int, _ height: Int, _ e: MTLRenderCommandEncoder, target: MTLSize, scale: SIMD2<Float>) {
        turn += 1; if known.count > 24 || turn & 255 == 0 { known = known.filter { turn - $0.value.last < 180 } }; let tw = Float(target.width), th = Float(target.height), w = min(tw, (tw * scale.x).rounded()), h = min(th, (th * scale.y).rounded()); guard w >= 1, h >= 1 else { return }
        e.setRenderPipelineState(pipe); e.setScissorRect(MTLScissorRect(x: Int((tw - w) / 2), y: Int((th - h) / 2), width: Int(w), height: Int(h)))
        for l in ls { func f(_ v: (Int32, Int32, Int32, Int32)) -> SIMD4<Float> { SIMD4(Float(v.0), Float(v.1), Float(v.2), Float(v.3)) }
            var o = One(dst: f(l.dst), crop: f(l.crop), color: .zero, screen: SIMD2(Float(width), Float(height)), scale: scale, alpha: max(0, min(1, l.alpha)), flags: l.flags & 3 | (l.format == 39 ? 4 : 0) | (l.flags >> 2 & 3) << 4, texel: SIMD2(1, 1))
            if l.flags & 1 != 0 { let a = Float(l.color >> 24) / 255, k = a / 255; o.color = SIMD4(Float(l.color & 255) * k, Float(l.color >> 8 & 255) * k, Float(l.color >> 16 & 255) * k, a) } else { guard let t = texture(l) else { continue }; o.texel = SIMD2(1 / Float(t.width), 1 / Float(t.height)); e.setFragmentTexture(t, index: 0) }
            e.setVertexBytes(&o, length: MemoryLayout<One>.stride, index: 0); e.setFragmentBytes(&o, length: MemoryLayout<One>.stride, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4) } }
}
