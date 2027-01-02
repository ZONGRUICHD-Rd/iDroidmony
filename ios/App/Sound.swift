// The sound: the machine sends parts of 20 ms ("PCM", stream, rate, channels | format << 8, bytes; the samples), each stream gets a player of its own.
import AVFoundation

final class Sound {
    private final class Stream { let node = AVAudioPlayerNode(); let format: AVAudioFormat; var last = Date(), queued = 0; init(_ f: AVAudioFormat) { format = f } }
    private let engine = AVAudioEngine(); private var streams: [UInt32: Stream] = [:]; private let q = DispatchQueue(label: "sound", qos: .userInteractive), rest: DispatchSourceTimer; private var resting = true
    init(_ w: Wire) {
        // nothing to play for some seconds: the sound's part of the phone is let go to sleep, it cost a wake-up every few ms
        rest = DispatchSource.makeTimerSource(queue: q); rest.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500)); rest.setEventHandler { [weak self] in guard let self, !self.resting, !self.streams.values.contains(where: { Date().timeIntervalSince($0.last) < 4 || $0.queued > 0 }) else { return }; for s in self.streams.values { s.node.stop(); self.engine.detach(s.node) }; self.streams = [:]; self.engine.pause(); self.resting = true }; rest.resume()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers]); try? AVAudioSession.sharedInstance().setActive(true)
        let th = Thread { while let h = w.read(20) { let n = Int(h.u32(16)); guard h.u32(0) == 0x4d43504d, n < 1 << 22, let d = n == 0 ? Data() : w.read(n) else { break }; self.q.async { self.play(h.u32(4), Double(h.u32(8)), Int(h.u32(12) & 255), Int(h.u32(12) >> 8), d) } } }
        th.qualityOfService = .userInteractive; th.name = "sound"; th.start()
        // headphones come and go, the microphone goes on: the engine stands still then, and what was in line is not played any more
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in self?.q.async { guard let self else { return }; for s in self.streams.values { s.node.stop(); self.engine.detach(s.node) }; self.streams = [:] } }
    }
    private func play(_ id: UInt32, _ rate: Double, _ ch: Int, _ kind: Int, _ d: Data) {
        let bytes = [1: 2, 2: 4, 3: 3, 4: 4][kind] ?? 0, frames = bytes == 0 || ch == 0 ? 0 : d.count / bytes / ch; guard frames > 0, let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(min(2, ch))) else { return }
        for (k, s) in streams where k != id && Date().timeIntervalSince(s.last) > 10 { s.node.stop(); engine.detach(s.node); streams[k] = nil }
        let s: Stream; if let o = streams[id], o.format.sampleRate == rate, o.format.channelCount == f.channelCount { s = o } else { if let o = streams[id] { o.node.stop(); engine.detach(o.node) }; s = Stream(f); streams[id] = s; engine.attach(s.node); engine.connect(s.node, to: engine.mainMixerNode, format: f) }
        resting = false; if !engine.isRunning { do { try AVAudioSession.sharedInstance().setActive(true); try engine.start() } catch { return } }; s.last = Date(); if s.queued > 12 { return } // late already: rather lose a part than stay behind
        guard let b = AVAudioPCMBuffer(pcmFormat: s.format, frameCapacity: AVAudioFrameCount(frames)), let o = b.floatChannelData else { return }; b.frameLength = AVAudioFrameCount(frames)
        d.withUnsafeBytes { r in for c in 0 ..< Int(s.format.channelCount) { for i in 0 ..< frames { let at = (i * ch + c) * bytes; let v: Float
            switch kind { case 1: v = Float(r.loadUnaligned(fromByteOffset: at, as: Int16.self)) / 32768; case 2: v = r.loadUnaligned(fromByteOffset: at, as: Float.self); case 3: v = Float(Int32(r[at]) << 8 | Int32(r[at + 1]) << 16 | Int32(Int8(bitPattern: r[at + 2])) << 24) / 2147483648; default: v = Float(r.loadUnaligned(fromByteOffset: at, as: Int32.self)) / 2147483648 }
            o[c][i] = v } } }
        guard engine.isRunning else { return }
        s.queued += 1; s.node.scheduleBuffer(b) { [weak self] in self?.q.async { s.queued -= 1 } }; if !s.node.isPlaying, engine.isRunning { s.node.play() }
    }
}
