// The phone's cameras for HarmonyOS (protocol/cam.h, drivers/camera/camera.cc): what native/camera.cc does with Android's Camera2. Pictures are NV21 with 16..235 in BT.709, as they lie on the sensor; HarmonyOS turns them.
import AVFoundation
import CoreImage
import UIKit

final class Lens: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    private static func device(_ front: Bool) -> AVCaptureDevice? { front ? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera].lazy.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first }
    /// iOS counts zoom from the widest lens, Android from the usual one.
    private static func base(_ d: AVCaptureDevice) -> CGFloat { d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera } ? CGFloat(truncating: d.virtualDeviceSwitchOverVideoZoomFactors.first ?? 1) : 1 }
    private static func formats(_ d: AVCaptureDevice) -> [(AVCaptureDevice.Format, Int, Int)] { d.formats.compactMap { f in let z = CMVideoFormatDescriptionGetDimensions(f.formatDescription), w = Int(z.width), h = Int(z.height); guard CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, w >= 640, w <= 1920, h <= 1440, w * 3 == h * 4 || w * 9 == h * 16, w & 3 == 0, h & 1 == 0 else { return nil }; return (f, w, h) } }
    /// Photos: the whole sensor, and what is cut out of its middle for the other shapes.
    private static func photos(_ d: AVCaptureDevice) -> [(Int, Int)] { var best = (0, 0); for (f, _, _) in formats(d) { for z in f.supportedMaxPhotoDimensions { let w = Int(z.width), h = Int(z.height); if w * 3 == h * 4, w <= 4096, w > best.0 { best = (w, h) } } }; let (w, h) = best; guard w > 0 else { return [(1920, 1080)] }; return [(w, h), (w, (w * 9 / 16) & ~1), (h & ~3, h & ~3), (w / 2 & ~3, h / 2 & ~1)] }

    /// CamInfo[]
    static func list() -> Data {
        var o = Data(); guard !UserDefaults.standard.bool(forKey: "noCamera"), AVCaptureDevice.authorizationStatus(for: .video) != .denied else { return o }
        for front in [false, true] { guard let d = device(front) else { continue }; var seen: [(Int, Int)] = []; for (_, w, h) in formats(d) where !seen.contains(where: { $0 == (w, h) }) { seen.append((w, h)) }; seen.sort { $0.0 * $0.1 > $1.0 * $1.1 }; seen = Array(seen.prefix(24)); if seen.isEmpty { continue }; let shots = photos(d), b = base(d); func i(_ v: Int) { o.put(UInt32(truncatingIfNeeded: v)) }
            i(front ? 1 : 0); i(front ? 1 : 0); i(front ? 270 : 90); i(d.hasFlash ? 1 : 0); let e = 0.1 as Float; i(Int(max(-4, d.minExposureTargetBias) / e)); i(Int(min(4, d.maxExposureTargetBias) / e)); i(shots[0].0); i(shots[0].1); o.put(e); o.put(Float(1 / b)); o.put(Float(min(10, d.maxAvailableVideoZoomFactor / b))); o.put(front ? 2.7 as Float : 6.8 as Float)
            i(seen.count); for k in 0 ..< 24 { i(k < seen.count ? seen[k].0 : 0); i(k < seen.count ? seen[k].1 : 0) }; i(shots.count); for k in 0 ..< 12 { i(k < shots.count ? shots[k].0 : 0); i(k < shots.count ? shots[k].1 : 0) } }
        return o }
    /// 0, or what Android's half says: -4 there is no light
    static func torch(_ level: Float) -> Int32 { guard let d = device(false), d.hasTorch else { return -4 }; do { try d.lockForConfiguration(); defer { d.unlockForConfiguration() }; if level <= 0 { d.torchMode = .off } else { try d.setTorchModeOn(level: max(0.05, min(AVCaptureDevice.maxAvailableTorchLevel, level))) }; return 0 } catch { print("camera: light: \(error.localizedDescription)"); return -5 } }
    static func failed(_ id: UInt32) -> Data { var d = Data(); d.put(id); d.put(UInt32(0)); d.put(UInt32(1)); d.append(Data(count: 20)); return d }

    let id: UInt32; private let s = AVCaptureSession(), d: AVCaptureDevice, out = AVCaptureVideoDataOutput(), stills = AVCapturePhotoOutput(), w, h, row, pw, ph, room, frame, at: Int, memory: UnsafeMutableRawPointer, send: (UInt32, Data) -> Void, base: CGFloat, ctx = CIContext(options: [.cacheIntermediates: false]), pictures = DispatchQueue(label: "pictures", qos: .userInteractive), lock = NSLock(), sessionLock = NSLock()
    private var busy = [false, false, false], live = true, flash = 0, shots: [Int64: Data] = [:]
    static func make(_ id: UInt32, _ c: Data, _ p: UnsafeMutableRawPointer, _ n: Int, _ send: @escaping (UInt32, Data) -> Void) -> (Lens?, Int32) {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { let g = DispatchSemaphore(value: 0); AVCaptureDevice.requestAccess(for: .video) { _ in g.signal() }; _ = g.wait(timeout: .now() + 13) }; guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return (nil, -13) }; guard let d = device(c.u32(4) == 1) else { return (nil, -19) }
        do { return (try Lens(id, d, c, p, n, send), 0) } catch { print("camera: \(error.localizedDescription)"); return (nil, -5) } }
    private init(_ id: UInt32, _ d: AVCaptureDevice, _ c: Data, _ p: UnsafeMutableRawPointer, _ n: Int, _ send: @escaping (UInt32, Data) -> Void) throws {
        let want = (Int(c.u32(16)), Int(c.u32(20))), all = Lens.formats(d); guard !all.isEmpty else { throw Trouble("no picture that fits") }; let big = all.filter { $0.1 >= want.0 && $0.2 >= want.1 }.min { $0.1 * $0.2 < $1.1 * $1.2 } ?? all.max { $0.1 * $0.2 < $1.1 * $1.2 }!, same = all.filter { $0.1 == big.1 && $0.2 == big.2 }
        func most(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { f.supportedMaxPhotoDimensions.filter { $0.width <= 4096 }.max { $0.width < $1.width } ?? CMVideoDimensions(width: Int32(big.1), height: Int32(big.2)) }; func fps(_ f: AVCaptureDevice.Format) -> Double { f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0 }
        let pick = same.max { (most($0.0).width, -abs(fps($0.0) - 30)) < (most($1.0).width, -abs(fps($1.0) - 30)) }!.0; w = big.1; h = big.2; row = (big.1 + 63) & ~63; frame = ((big.1 + 63) & ~63) * big.2 * 3 / 2; at = frame * 3; room = n - at; memory = p; self.id = id; self.d = d; self.send = send; base = Lens.base(d); let a = (Int(c.u32(24)), Int(c.u32(28)))
        let l = Lens.photos(d); (pw, ph) = a.0 > 0 && a.1 > 0 ? l.min { func far(_ z: (Int, Int)) -> Double { let r = Double(z.0 * a.1) / Double(z.1 * a.0), k = Double(z.0 * z.1) / Double(a.0 * a.1); return (max(r, 1 / r) - 1) * 20 + (k < 1 ? 1 / k - 1 : (k - 1) * 0.2) }; return far($0) < far($1) }! : (0, 0); super.init(); guard room > (pw + 64) * ph * 3 / 2 else { throw Trouble("too little memory") }
        s.beginConfiguration(); s.sessionPreset = .inputPriority; let i = try AVCaptureDeviceInput(device: d); guard s.canAddInput(i) else { throw Trouble("no input") }; s.addInput(i); s.automaticallyConfiguresCaptureDeviceForWideColor = false; s.automaticallyConfiguresApplicationAudioSession = false
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]; out.alwaysDiscardsLateVideoFrames = true; out.setSampleBufferDelegate(self, queue: pictures); guard s.canAddOutput(out) else { throw Trouble("no output") }; s.addOutput(out); if pw > 0, s.canAddOutput(stills) { s.addOutput(stills) }
        try d.lockForConfiguration(); d.activeFormat = pick; if pick.supportedColorSpaces.contains(.sRGB) { d.activeColorSpace = .sRGB }; pace(5, 30); d.unlockForConfiguration(); if pw > 0 { stills.maxPhotoDimensions = most(pick); stills.maxPhotoQualityPrioritization = .balanced }; for o in [out, stills] as [AVCaptureOutput] { if let k = o.connection(with: .video) { if k.isVideoOrientationSupported { k.videoOrientation = .landscapeRight }; if k.isVideoMirroringSupported { k.automaticallyAdjustsVideoMirroring = false; k.isVideoMirrored = false } } }; s.commitConfiguration(); zoom(c.f32(44))
        NotificationCenter.default.addObserver(self, selector: #selector(broke), name: .AVCaptureSessionRuntimeError, object: s); print("camera: \(d.localizedName), \(w)x\(h), photos \(pw)x\(ph)") }
    @objc private func broke(_ n: Notification) { print("camera: \(n.userInfo?[AVCaptureSessionErrorKey] ?? "")"); DispatchQueue.global(qos: .userInitiated).async { [weak self] in guard let self else { return }; self.sessionLock.lock(); defer { self.sessionLock.unlock() }; self.lock.lock(); let on = self.live; self.lock.unlock(); if on { self.s.startRunning() } } }
    /// The struct PhoneCamera for the answer.
    func about(_ c: Data) -> Data { var o = c; for (k, v) in [(16, w), (20, h), (24, pw), (28, ph), (32, row), (36, 3), (40, 0), (48, frame), (52, at)] { o.put(at: k, UInt32(v)) }; return o }
    func start() { sessionLock.lock(); defer { sessionLock.unlock() }; lock.lock(); let on = live; lock.unlock(); if on { s.startRunning() } }
    func close() { NotificationCenter.default.removeObserver(self, name: .AVCaptureSessionRuntimeError, object: s); lock.lock(); live = false; lock.unlock(); sessionLock.lock(); s.stopRunning(); sessionLock.unlock(); pictures.sync {} }
    func free(_ i: Int) { lock.lock(); if i >= 0, i < 3 { busy[i] = false }; lock.unlock() }
    private func locked(_ f: () -> Void) { do { try d.lockForConfiguration(); f(); d.unlockForConfiguration() } catch { print("camera: \(error.localizedDescription)") } }
    private func zoom(_ z: Float) { locked { d.videoZoomFactor = max(d.minAvailableVideoZoomFactor, min(d.maxAvailableVideoZoomFactor, CGFloat(z > 0 ? z : 1) * base)) } }
    private func pace(_ a: Int, _ b: Int) {
        guard let r = d.activeFormat.videoSupportedFrameRateRanges.max(by: { $0.maxFrameRate < $1.maxFrameRate }), b > 0 else { return }
        let hi = max(r.minFrameRate, min(r.maxFrameRate, Double(b))), lo = max(r.minFrameRate, min(hi, Double(max(1, a))))
        func clamp(_ t: CMTime) -> CMTime { CMTimeMinimum(r.maxFrameDuration, CMTimeMaximum(r.minFrameDuration, t)) }
        let mn = clamp(CMTime(value: 1, timescale: CMTimeScale(max(1, Int32(hi.rounded())))))
        let mx = CMTimeMaximum(mn, clamp(CMTime(value: 1, timescale: CMTimeScale(max(1, Int32(lo.rounded()))))))
        d.activeVideoMinFrameDuration = .invalid; d.activeVideoMaxFrameDuration = .invalid
        d.activeVideoMinFrameDuration = mn; d.activeVideoMaxFrameDuration = mx
    }
    /// CMsg of C_SET
    func set(_ m: Data) { guard m.count == 56 else { return }; let a = m.f32(32), b = m.f32(36); switch m.u32(16) {
        case 0: zoom(a)
        case 1: flash = Int(a); if d.hasTorch { locked { d.torchMode = flash == 3 ? .on : .off } }
        case 2: locked { d.setExposureTargetBias(max(d.minExposureTargetBias, min(d.maxExposureTargetBias, a * 0.1))) }
        case 3: locked { let k: AVCaptureDevice.FocusMode = a == 1 ? .continuousAutoFocus : a == 2 ? .autoFocus : .locked; if a == 1 { if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }; if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5); if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } } }; if d.isFocusModeSupported(k) { d.focusMode = k } }
        case 4: locked { let p = CGPoint(x: Double(max(0, min(1, a))), y: Double(max(0, min(1, b)))); if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = p; if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus } }; if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = p; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } } }
        case 5: if a.isFinite, b.isFinite { let ia = Int(max(-1e9, min(1e9, a))), ib = Int(max(-1e9, min(1e9, b))); locked { pace(ia, ib) } }
        default: break } }

    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let p = CMSampleBufferGetImageBuffer(b), CVPixelBufferGetWidth(p) == w, CVPixelBufferGetHeight(p) == h else { return }; lock.lock(); let k = live ? busy.firstIndex(of: false) : nil; if let k { busy[k] = true }; lock.unlock(); guard let k else { return }; Lens.lay(p, memory + k * frame, row, h); var x = Data(); x.put(UInt32(k)); send(Phone.K.frame, x) }
    /// NV12 as NV21
    private static func lay(_ p: CVPixelBuffer, _ to: UnsafeMutableRawPointer, _ row: Int, _ h: Int) { CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }; let w = CVPixelBufferGetWidth(p), a = CVPixelBufferGetBytesPerRowOfPlane(p, 0), b = CVPixelBufferGetBytesPerRowOfPlane(p, 1); guard let y = CVPixelBufferGetBaseAddressOfPlane(p, 0), let c = CVPixelBufferGetBaseAddressOfPlane(p, 1) else { return }
        for i in 0 ..< h { memcpy(to + i * row, y + i * a, w) }; for i in 0 ..< h / 2 { let f = (c + i * b).assumingMemoryBound(to: UInt16.self), t = (to + row * h + i * row).assumingMemoryBound(to: UInt16.self); for x in 0 ..< w / 2 { t[x] = f[x].byteSwapped } } }

    /// CMsg of C_SHOT
    func shoot(_ m: Data) { guard m.count == 56 else { return }; guard live, s.outputs.contains(stills), stills.availablePhotoPixelFormatTypes.contains(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) || stills.availablePhotoPixelFormatTypes.contains(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) else { send(Phone.K.photo, Lens.failed(m.u32(40))); return }
        let kind = [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange].first { stills.availablePhotoPixelFormatTypes.contains($0) }!, c = AVCapturePhotoSettings(format: [kCVPixelBufferPixelFormatTypeKey as String: kind]); c.maxPhotoDimensions = stills.maxPhotoDimensions; c.photoQualityPrioritization = .balanced; let f: AVCaptureDevice.FlashMode = flash == 1 ? .on : flash == 2 ? .auto : .off; if stills.supportedFlashModes.contains(f) { c.flashMode = f }
        lock.lock(); shots[c.uniqueID] = m; lock.unlock(); stills.capturePhoto(with: c, delegate: self) }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        lock.lock(); let m = shots.removeValue(forKey: p.resolvedSettings.uniqueID), on = live; lock.unlock(); guard let m, on else { return }; let n = m.u32(40), raw = m.u32(16) == 1; func no(_ w: String) { print("camera: photo: \(w)"); send(Phone.K.photo, Lens.failed(n)) }; guard error == nil, let b = p.pixelBuffer else { no(error?.localizedDescription ?? "nothing"); return }
        var i = CIImage(cvPixelBuffer: b); let e = i.extent, k = max(CGFloat(pw) / e.width, CGFloat(ph) / e.height); if k != 1 { i = i.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true) }; let x = ((i.extent.width - CGFloat(pw)) / 2).rounded(.down), y = ((i.extent.height - CGFloat(ph)) / 2).rounded(.down); i = i.transformed(by: CGAffineTransform(translationX: -x, y: -y)).cropped(to: CGRect(x: 0, y: 0, width: pw, height: ph)); let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        var a = Data(); func done(_ len: Int, _ st: Int) { a.put(n); a.put(UInt32(len)); a.put(UInt32(0)); a.put(UInt32(raw ? 1 : 0)); a.put(UInt32(pw)); a.put(UInt32(ph)); a.put(UInt32(st)); a.put(UInt32(0)); send(Phone.K.photo, a) }
        if raw { var q: CVPixelBuffer?; CVPixelBufferCreate(nil, pw, ph, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &q); guard let q else { no("memory"); return }; CVBufferSetAttachment(q, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate); ctx.render(i, to: q, bounds: i.extent, colorSpace: sRGB); let st = (pw + 63) & ~63, len = st * ph * 3 / 2; guard len <= room else { no("too large"); return }; lock.lock(); let still = live; if still { Lens.lay(q, memory + at, st, ph) }; lock.unlock(); if still { done(len, st) } }
        else { let up = [90: 6, 180: 3, 270: 8][Int(m.u32(20))] ?? 1, q = Int(m.u32(24)); guard let j = ctx.jpegRepresentation(of: i.settingProperties([kCGImagePropertyOrientation as String: up]), colorSpace: sRGB, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: Float(q < 1 || q > 100 ? 95 : q) / 100]), !j.isEmpty, j.count <= room else { no("not compressed"); return }; lock.lock(); let still = live; if still { j.withUnsafeBytes { _ = memcpy(memory + at, $0.baseAddress!, j.count) } }; lock.unlock(); if still { done(j.count, 0) } } }
}
