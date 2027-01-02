// Films: the phone's own video chip decodes for HarmonyOS (drivers/video/omx.cc, ios/guest/phone.cc). H.264 and HEVC come as they stand in a film (start codes); the finished picture is laid into memory that the machine sees, too.
// What native/video.h does with Android's MediaCodec. Without UIKit, so that a Mac can try it: ios/test/decode.swift
import CoreMedia
import Foundation
import VideoToolbox

final class Decoder {
    /// VMsg (protocol/disp.h)
    struct Order { var op, color, flags, eos: UInt32; var pts: Int64; var size, uv: UInt64; var w, h, stride, status, ready, inflight, err, wait: Int32 }
    static let into: UInt32 = 1, out: UInt32 = 2, flush: UInt32 = 3, there: UInt32 = 1 << 31
    private struct Picture { let b: CVPixelBuffer; let pts: Int64 }
    private let hevc: Bool, memory: UnsafeMutableRawPointer, room, at: Int, lock = NSCondition(); private var session: VTDecompressionSession?, format: CMVideoFormatDescription?, sets: [Int: Data] = [:], ten = false, wants = false
    private var ready: [Picture] = [], flying = 0, w = 0, h = 0, bad: OSStatus = 0, depth = 0, ended = false, said = false, key = true, age = 0
    init(hevc: Bool, _ m: UnsafeMutableRawPointer, _ n: Int, out: Int) { self.hevc = hevc; memory = m; room = n; at = out }
    func close() { if let s = session { VTDecompressionSessionWaitForAsynchronousFrames(s); VTDecompressionSessionInvalidate(s) }; session = nil }

    /// The pieces between start codes.
    private static func pieces(_ p: UnsafeRawBufferPointer) -> [Range<Int>] { var l: [Range<Int>] = [], i = 0, from = -1; let n = p.count; while i + 2 < n { if p[i + 2] > 1 { i += 3 } else if p[i] == 0, p[i + 1] == 0, p[i + 2] == 1 { if from >= 0 { var e = i; while e > from, p[e - 1] == 0 { e -= 1 }; l.append(from ..< e) }; from = i + 3; i += 3 } else { i += 1 } }; if from >= 0, from < n { var e = n; while e > from + 1, p[e - 1] == 0 { e -= 1 }; l.append(from ..< e) }; return l.filter { !$0.isEmpty } }
    private func kind(_ b: UInt8) -> Int { hevc ? Int(b >> 1 & 63) : Int(b & 31) }

    private func make() -> Bool {
        let order = hevc ? [32, 33, 34] : [7, 8], l = order.compactMap { sets[$0] }; guard l.count == order.count else { return false }; var f: CMVideoFormatDescription?; let sizes = l.map(\.count), ns = l.map { $0 as NSData }, ps = ns.map { $0.bytes.assumingMemoryBound(to: UInt8.self) }
        let e = withExtendedLifetime(ns) { hevc ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: ps.count, parameterSetPointers: ps, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &f) : CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: ps.count, parameterSetPointers: ps, parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &f) }; guard e == 0, let f else { bad = e; return false }
        let d = CMVideoFormatDescriptionGetDimensions(f), q = l[hevc ? 1 : 0]
        if let s = session, ten == wants, VTDecompressionSessionCanAcceptFormatDescription(s, formatDescription: f) { format = f; lock.lock(); w = Int(d.width); h = Int(d.height); lock.unlock(); return true }
        let switched = session != nil && ten != wants; close(); if switched { lock.lock(); ready = []; lock.unlock() }; format = f
        // how many pictures may have to wait for one that is shown before them: none in the simplest kind of H.264, which knows no such pictures
        depth = !hevc && q.count > 1 && q[q.startIndex + 1] == 66 ? 0 : 4; lock.lock(); w = Int(d.width); h = Int(d.height); lock.unlock(); var s: VTDecompressionSession?
        let kind = wants ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, r = VTDecompressionSessionCreate(allocator: nil, formatDescription: f, decoderSpecification: nil, imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: kind, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, outputCallback: nil, decompressionSessionOut: &s)
        ten = wants; session = s; bad = r; if !said { said = true; print("film: \(hevc ? "HEVC" : "H.264") \(d.width)x\(d.height)\(ten ? ", ten bits" : ""): \(r)") }; return r == 0 && s != nil }

    /// A piece of the film. 0, 3: later, or -1
    private func feed(_ n: Int, _ pts: Int64) -> Int32 {
        lock.lock(); let full = ready.count + flying >= 17; lock.unlock(); if full { return 3 }; let p = UnsafeRawBufferPointer(start: memory, count: n); var body = Data(capacity: n + 16), picture = false, start = false, fresh = false
        for r in Decoder.pieces(p) { let k = kind(p[r.lowerBound]), set = hevc ? (32 ... 34).contains(k) : k == 7 || k == 8; if set { let d = Data(p[r]); if sets[k] != d { sets[k] = d; fresh = true }; continue }; if hevc ? k < 32 : (1 ... 5).contains(k) { picture = true; if hevc ? (16 ... 23).contains(k) : k == 5 { start = true } }; withUnsafeBytes(of: UInt32(r.count).bigEndian) { body.append(contentsOf: $0) }; body.append(contentsOf: p[r]) }
        if fresh || (session != nil && ten != wants) || (session == nil && !sets.isEmpty) { if !make(), picture { return bad == 0 ? 0 : -1 } }; guard picture, let s = session, let f = format else { return 0 }; if key, !start { age += 1; if age < 30 { return 0 } }; key = false // nothing can be made of what comes before the first whole picture
        var b: CMBlockBuffer?, sample: CMSampleBuffer?; let size = body.count; guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &b) == 0, let b, body.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: b, offsetIntoDestination: 0, dataLength: size) }) == 0 else { return -1 }
        var t = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: pts, timescale: 1_000_000), decodeTimeStamp: .invalid), z = size; guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: b, formatDescription: f, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &t, sampleSizeEntryCount: 1, sampleSizeArray: &z, sampleBufferOut: &sample) == 0, let sample else { return -1 }
        lock.lock(); flying += 1; lock.unlock(); let e = VTDecompressionSessionDecodeFrame(s, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression], infoFlagsOut: nil) { [weak self] st, _, image, _, _ in guard let self else { return }; self.lock.lock(); self.flying -= 1; if st == 0, let image { let i = self.ready.firstIndex { $0.pts > pts } ?? self.ready.count; self.ready.insert(Picture(b: image, pts: pts), at: i) } else if st != 0 { print("film: a picture is missing: \(st)") }; self.lock.signal(); self.lock.unlock() }
        if e != 0 { lock.lock(); flying -= 1; lock.unlock(); print("film: \(e)"); if e == kVTInvalidSessionErr { close(); key = true; age = 0; return 0 }; return 0 }; return 0 }

    /// The next picture, if there is one that nothing can come before any more.
    private func give(_ m: inout Order, _ to: (UnsafeMutableRawPointer, Int)?) -> Int32 {
        let last = m.eos != 0; if last, !ended { ended = true; if let s = session { VTDecompressionSessionWaitForAsynchronousFrames(s) } }; lock.lock(); let end = Date(timeIntervalSinceNow: 0.02); func due() -> Bool { ready.count > (last ? 0 : depth) }; while !due(), m.wait != 0 || last, flying > 0 { if !lock.wait(until: end) { break } }
        guard due() else { let none = last && flying == 0 && ready.isEmpty; lock.unlock(); return none ? 2 : 0 }; let p = ready[0], pw = CVPixelBufferGetWidth(p.b), ph = CVPixelBufferGetHeight(p.b); if Int(m.w) < min(pw, w) || Int(m.h) < min(ph, h) { lock.unlock(); return 0 }; ready.removeFirst(); lock.unlock(); m.pts = p.pts; let r = copy(p.b, m, to ?? (memory + at, room - at)); if r, to != nil { m.flags |= Decoder.there }; return r ? 1 : -1 }
    private func copy(_ b: CVPixelBuffer, _ m: Order, _ place: (UnsafeMutableRawPointer, Int)) -> Bool {
        guard CVPixelBufferLockBaseAddress(b, .readOnly) == 0 else { return false }; defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }; guard let y = CVPixelBufferGetBaseAddressOfPlane(b, 0), let c = CVPixelBufferGetBaseAddressOfPlane(b, 1) else { return false }; let p10 = CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, H = min(CVPixelBufferGetHeight(b), h), W = (min(CVPixelBufferGetWidth(b), w) + 1) & ~1, row = W * (p10 ? 2 : 1), to = Int(m.stride), uv = Int(m.uv), C = (H + 1) / 2
        guard p10 == (m.color == 35 || m.color == 36), to >= row, uv >= to * H, uv + to * C <= place.1 else { print("film: \(W)x\(H) does not fit: rows of \(to), format \(m.color)"); return false }; let o = place.0, a = CVPixelBufferGetBytesPerRowOfPlane(b, 0), k = CVPixelBufferGetBytesPerRowOfPlane(b, 1), swap = m.color == 25 || m.color == 36
        for i in 0 ..< H { memcpy(o + i * to, y + i * a, row) }; for i in 0 ..< C { let f = c + i * k, t = o + uv + i * to; if !swap { memcpy(t, f, row) } else if p10 { let f = f.assumingMemoryBound(to: UInt32.self), t = t.assumingMemoryBound(to: UInt32.self); for x in 0 ..< row / 4 { t[x] = f[x] << 16 | f[x] >> 16 } } else { let f = f.assumingMemoryBound(to: UInt16.self), t = t.assumingMemoryBound(to: UInt16.self); for x in 0 ..< row / 2 { t[x] = f[x].byteSwapped } } }; return true }

    /// to: where a picture shall lie, if not behind what comes in.
    func act(_ q: Order, to: (UnsafeMutableRawPointer, Int)? = nil) -> Order { var m = q; m.err = 0; m.flags &= ~Decoder.there; switch q.op {
        case Decoder.into: wants = q.color == 35 || q.color == 36; m.status = q.size <= UInt64(at) ? feed(Int(q.size), q.pts) : -1
        case Decoder.out: m.status = give(&m, to)
        case Decoder.flush: if let s = session { VTDecompressionSessionWaitForAsynchronousFrames(s) }; lock.lock(); ready = []; lock.unlock(); ended = false; key = true; age = 0; m.status = 0
        default: m.status = -1 }
        lock.lock(); m.w = Int32(w); m.h = Int32(h); let due = ended ? ready.count : max(0, ready.count - depth); m.ready = Int32(due); m.inflight = Int32(min(11 - min(11, due), flying + (ended ? ready.count - due : 0))); m.err = bad; // pictures that wait for what comes before them come with the next piece, not by asking: HarmonyOS' side asked a thousand times a second
        lock.unlock(); return m }
}
