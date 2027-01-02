// HarmonyOS' own boot film, played by iOS. In the machine its player unpacks every picture with translated code, ten in a second; here the phone does it. The machine sends the film once (ios/guest/host.cc, film): a film, or a ZIP of pictures with the number of
// pictures per second in config.json. It lies over the machine's screen until HarmonyOS has started, is played once, and its last picture stays, as on a HarmonyOS phone.
import AVFoundation
import ImageIO
import SwiftUI
import UIKit

/// The film on the phone, under the name the machine gives it. One that iOS cannot play is not asked for again.
enum Films {
    private static var d: UserDefaults { .standard }; private static var mark: String { Boxes.kind.mark } // each firmware has its own
    static func file(_ kind: String) -> URL { Files.home.appendingPathComponent(mark + "film." + kind) }
    static var here: URL? { guard d.bool(forKey: mark + "filmGood"), let k = d.string(forKey: mark + "filmKind"), Files.has(file(k)) else { return nil }; return file(k) }
    /// For the machine: which one it need not send.
    static var word: String { guard let n = d.string(forKey: mark + "filmName") else { return "" }; return !d.bool(forKey: mark + "filmGood") ? "no-" + n : here == nil ? "" : n }
    static func keep(_ name: String, _ kind: String, _ b: Data) -> URL? { for k in ["mp4", "zip"] { Files.remove(file(k)) }; guard (try? b.write(to: file(kind), options: .atomic)) != nil else { return nil }; d.set(name, forKey: mark + "filmName"); d.set(kind, forKey: mark + "filmKind"); d.set(true, forKey: mark + "filmGood"); return file(kind) }
    static func bad(_ why: String) { print("the boot film: \(why)"); d.set(false, forKey: mark + "filmGood"); for k in ["mp4", "zip"] { Files.remove(file(k)) } }
}

/// The pictures of a ZIP, unpacked a little ahead.
final class Reel {
    private struct Part { let name: String, at, packed, size, how: Int }
    private let d: Data; private var parts: [Part] = []; private(set) var rate = 30; private var ready: [CGImage] = [], next = 0, busy = false, failed = 0; private let lock = NSLock(), q = DispatchQueue(label: "film", qos: .userInitiated)
    var count: Int { parts.count }
    init?(_ u: URL) {
        guard let b = try? Data(contentsOf: u, options: .mappedIfSafe), b.count > 22 else { return nil }; d = b; func two(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }; func four(_ o: Int) -> Int { two(o) | two(o + 2) << 16 }
        var e = b.count - 22; while e >= 0, e > b.count - 66000, four(e) != 0x06054b50 { e -= 1 }; guard e >= 0, four(e) == 0x06054b50 else { return nil }; var at = four(e + 16)
        for _ in 0 ..< two(e + 10) { guard at + 46 <= b.count, four(at) == 0x02014b50 else { return nil }; let n = two(at + 28), local = four(at + 42), end = at + 46 + n; guard end <= b.count, local + 30 <= b.count, four(local) == 0x04034b50 else { return nil }
            let path = String(decoding: b[at + 46 ..< end], as: UTF8.self), p = Part(name: path.split(separator: "/").last.map(String.init) ?? "", at: local + 30 + two(local + 26) + two(local + 28), packed: four(at + 20), size: four(at + 24), how: two(at + 10)); at = end + two(at + 30) + two(at + 32)
            guard !path.hasSuffix("/"), p.size > 0, p.size < 1 << 26, p.at + p.packed <= b.count else { continue }; if p.name == "config.json" { if let c = bytes(p), let j = try? JSONSerialization.jsonObject(with: c) as? [String: Any], let r = j["FrameRate"] as? Int, r == 30 || r == 60 { rate = r } } else { parts.append(p) } }
        parts.sort { $0.name < $1.name }; guard parts.count > 1, picture(0) != nil else { return nil }; fill()
    }
    private func bytes(_ p: Part) -> Data? { let s = d.subdata(in: p.at ..< p.at + p.packed); if p.how == 0 { return s }; guard p.how == 8 else { return nil }; var o = Data(capacity: p.size); try? Inflater().feed(s, last: true) { o.append($0) }; return o.count == p.size ? o : nil }
    private func picture(_ i: Int) -> CGImage? { guard let b = bytes(parts[i]), let s = CGImageSourceCreateWithData(b as CFData, nil) else { return nil }; return CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
    var done: Bool { lock.lock(); defer { lock.unlock() }; return !busy && ready.isEmpty && (next >= parts.count || failed >= 5) }
    /// The next picture, nil if it is not ready yet: the one before stays then.
    func take() -> CGImage? { lock.lock(); let p = ready.isEmpty ? nil : ready.removeFirst(); lock.unlock(); fill(); return p }
    private func fill() { lock.lock(); let go = !busy && ready.count < 6 && failed < 5 && next < parts.count; if go { busy = true }; lock.unlock(); guard go else { return }
        q.async { [weak self] in while let s = self { s.lock.lock(); let full = s.ready.count >= 8 || s.failed >= 5 || s.next >= s.parts.count; if full { s.busy = false; s.lock.unlock(); return }; let i = s.next, end = min(s.parts.count, i + 3); s.next = end; s.lock.unlock()
            var three = [CGImage?](repeating: nil, count: end - i); let l = NSLock(); DispatchQueue.concurrentPerform(iterations: end - i) { k in let p = autoreleasepool { s.picture(i + k) }; l.lock(); three[k] = p; l.unlock() }; let good = three.compactMap { $0 }; s.lock.lock(); s.ready += good; s.failed = good.isEmpty ? s.failed + 1 : 0; s.lock.unlock() } } }
}

final class FilmView: UIView {
    private var player: AVPlayer?, moving: AVPlayerLayer?, watch: NSKeyValueObservation?, reel: Reel?, link: CADisplayLink?; private let still = CALayer(); private var due = 0.0, bad: (String) -> Void
    /// For the test: how many pictures of a ZIP have been shown.
    private(set) var shown = 0; var time: Double { player?.currentTime().seconds ?? 0 }
    init(_ u: URL, bad: @escaping (String) -> Void) {
        self.bad = bad; super.init(frame: .zero); backgroundColor = .black; isUserInteractionEnabled = false; NotificationCenter.default.addObserver(self, selector: #selector(wake), name: UIApplication.didBecomeActiveNotification, object: nil)
        if u.pathExtension == "zip" { DispatchQueue.global(qos: .userInitiated).async { let r = Reel(u); DispatchQueue.main.async { [weak self] in guard let self else { return }; guard let r else { return self.bad("no pictures in it") }; self.reel = r; self.layer.addSublayer(self.still); self.still.contentsGravity = .resize; self.setNeedsLayout(); if self.window != nil { self.run() } } } }
        else { let i = AVPlayerItem(url: u), p = AVPlayer(playerItem: i); p.isMuted = true; p.preventsDisplaySleepDuringVideoPlayback = false; let l = AVPlayerLayer(player: p); l.videoGravity = .resizeAspect; layer.addSublayer(l); p.actionAtItemEnd = .pause; watch = i.observe(\.status) { i, _ in if i.status == .failed { let e = i.error?.localizedDescription ?? "?"; DispatchQueue.main.async { [weak self] in self?.bad(e) } } }; player = p; moving = l; p.play() }
    }
    required init(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func wake() { player?.play() }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { link?.invalidate(); link = nil; player?.pause() } else { player?.play(); if let r = reel, !r.done { run() } } }
    override func layoutSubviews() { super.layoutSubviews(); CATransaction.begin(); CATransaction.setDisableActions(true); moving?.frame = bounds; let s = min(bounds.width, bounds.height); still.frame = CGRect(x: (bounds.width - s) / 2, y: (bounds.height - s) / 2, width: s, height: s) /* as HarmonyOS' player lays them */; CATransaction.commit() }
    private func run() { guard link == nil else { return }; let l = CADisplayLink(target: Weak(self), selector: #selector(Weak.step(_:))); l.preferredFramesPerSecond = 60; l.add(to: .main, forMode: .common); link = l; due = 0 }
    fileprivate func step(_ l: CADisplayLink) { guard let r = reel, l.timestamp >= due - 0.004 else { return }; guard let p = r.take() else { if r.done { link?.invalidate(); link = nil }; return }; let each = 1 / Double(r.rate); due = due == 0 || l.timestamp - due > 0.1 ? l.timestamp + each : due + each; CATransaction.begin(); CATransaction.setDisableActions(true); still.contents = p; CATransaction.commit(); shown += 1 }
    /// A display link holds on to its target.
    private final class Weak: NSObject { weak var v: FilmView?; init(_ v: FilmView) { self.v = v }; @objc func step(_ l: CADisplayLink) { if let v { v.step(l) } else { l.invalidate() } } }
}
struct FilmBox: UIViewRepresentable { let file: URL; let bad: (String) -> Void; func makeUIView(context: Context) -> FilmView { FilmView(file, bad: bad) }; func updateUIView(_ v: FilmView, context: Context) {} }
