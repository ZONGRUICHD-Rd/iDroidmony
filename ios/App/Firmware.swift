// The firmware: from HUAWEI's server or from a file, straight into the disks of the virtual machine. What shared/src/jvmMain/kotlin/Firmware.kt is on Android, with one difference: the images are not taken apart,
// the virtual machine's kernel reads them as they are.
import Compression
import CryptoKit
import Foundation

struct Trouble: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }

/// Something a package is read from: its size, some bytes, and everything from a place on in order.
protocol Source: AnyObject { var size: Int64 { get }; func read(_ at: Int64, _ count: Int) throws -> Data; func parts(_ from: Int64, _ to: Int64, _ take: (Data) throws -> Void) throws; func cancel() }

final class FileSource: Source {
    private let f: FileHandle, url: URL, scoped: Bool, lock = NSLock(); let size: Int64; private var over = false
    init(_ u: URL) throws { url = u; scoped = u.startAccessingSecurityScopedResource(); f = try FileHandle(forReadingFrom: u); size = Int64(try f.seekToEnd()) }
    deinit { try? f.close(); if scoped { url.stopAccessingSecurityScopedResource() } }
    func read(_ at: Int64, _ count: Int) throws -> Data {
        if count == 0 { return Data() }
        guard at >= 0, count > 0, Int64(count) <= size - at else { throw Trouble(t("The package is cut off.", "固件包不完整。")) }
        try f.seek(toOffset: UInt64(at)); guard let d = try f.read(upToCount: count), d.count == count else { throw Trouble(t("The package is cut off.", "固件包不完整。")) }; return d
    }
    func parts(_ from: Int64, _ to: Int64, _ take: (Data) throws -> Void) throws { var at = from; while at < to { lock.lock(); let stop = over; lock.unlock(); if stop { throw CancellationError() }; let n = Int(min(4 << 20, to - at)); try autoreleasepool { try take(read(at, n)) }; at += Int64(n) } }
    func cancel() { lock.lock(); over = true; lock.unlock() }
}

/// HUAWEI's server gives one connection about 4 MB a second, so sixteen fetch the package at once; the parts are handed on in order.
final class NetSource: Source {
    static let lines = 16, spare = 8, part = 2 << 20
    private let url: URL, session: URLSession, lock = NSCondition(); private var over = false; private(set) var size: Int64 = 0
    static func clean(_ a: String) throws -> URL {
        guard let u = URLComponents(string: a.trimmingCharacters(in: .whitespacesAndNewlines)), let h = u.host?.lowercased(), u.user == nil, u.port == nil, ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { throw Trouble(t("Not an address.", "这不是一个网址。")) }
        guard ["dbankcdn.com", "dbankcdn.cn", "hicloud.com", "huawei.com"].contains(where: { h == $0 || h.hasSuffix("." + $0) }) else { throw Trouble(t("Not one of HUAWEI's servers.", "这不是HUAWEI的服务器。")) }
        var c = u; c.scheme = "https"; guard let r = c.url else { throw Trouble(t("Not an address.", "这不是一个网址。")) }; return r
    }
    init(_ url: URL) { self.url = url; let c = URLSessionConfiguration.ephemeral; c.httpMaximumConnectionsPerHost = NetSource.lines; c.timeoutIntervalForRequest = 25; c.urlCache = nil; c.waitsForConnectivity = false; c.timeoutIntervalForResource = 3600 /* of one part: a slow line may take minutes for it, and one that is dead is found after 25 s */; session = URLSession(configuration: c) }
    convenience init(_ a: String) throws { self.init(try NetSource.clean(a)) }
    deinit { session.invalidateAndCancel() }
    func open() throws { if size == 0 { _ = try read(0, 4, left: 25) } }
    func cancel() { lock.lock(); over = true; lock.broadcast(); lock.unlock(); session.invalidateAndCancel() }
    /// Fetches [at, at+count), again and again for fifteen minutes if it has to. The time in which iOS lets the app sleep does not count: the download goes on where it was.
    private func fetch(_ at: Int64, _ count: Int, _ left: Double = 900, _ done: @escaping (Result<Data, Error>) -> Void) {
        var q = URLRequest(url: url); q.setValue("bytes=\(at)-\(at + Int64(count) - 1)", forHTTPHeaderField: "Range")
        lock.lock(); let stop = over; lock.unlock(); if stop { done(.failure(CancellationError())); return }; let began = Date()
        session.dataTask(with: q) { [self] d, r, e in let h = r as? HTTPURLResponse
            if let d, let h, h.statusCode == 206 {
                let total = h.value(forHTTPHeaderField: "Content-Range").flatMap { Int64($0.split(separator: "/").last ?? "") }
                if d.count == count { if let total, size == 0 { lock.lock(); if size == 0 { size = total }; lock.unlock() }; done(.success(d)); return }
                if let total, at + Int64(count) > total { done(.failure(Trouble(t("The package is cut off.", "固件包不完整。")))); return }
            }
            if let h, [403, 404, 410].contains(h.statusCode) { done(.failure(Trouble(t("HUAWEI's server no longer has this package (\(h.statusCode)).", "HUAWEI的服务器上已经没有这个固件包（\(h.statusCode)）。")))); return }
            if let h, h.statusCode == 200 { done(.failure(Trouble(t("The server does not give parts of files.", "服务器不支持分段下载。")))); return }
            if let h, (400 ..< 500).contains(h.statusCode), h.statusCode != 408, h.statusCode != 429 { done(.failure(Trouble(t("The server refused the request (\(h.statusCode)).", "服务器拒绝了请求（\(h.statusCode)）。")))); return }
            lock.lock(); let stop = over; lock.unlock()
            let left = left - 1.5 - min(30, Date().timeIntervalSince(began)); if stop || left < 0 { done(.failure(stop ? CancellationError() : (e ?? Trouble(t("The connection was lost.", "网络连接中断。"))))); return }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { self.fetch(at, count, left, done) }
        }.resume()
    }
    func read(_ at: Int64, _ count: Int) throws -> Data {
        if count == 0 { return Data() }
        guard at >= 0, count > 0, size == 0 || Int64(count) <= size - at else { throw Trouble(t("The package is cut off.", "固件包不完整。")) }
        return try read(at, count, left: 900)
    }
    private func read(_ at: Int64, _ count: Int, left: Double) throws -> Data { let s = DispatchSemaphore(value: 0); var r: Result<Data, Error>!; fetch(at, count, left) { r = $0; s.signal() }; s.wait(); return try r.get() }
    func parts(_ from: Int64, _ to: Int64, _ take: (Data) throws -> Void) throws {
        var finished = false; defer { if !finished { cancel() } }
        let P = Int64(NetSource.part), n = Int((to - from + P - 1) / P); var have: [Int: Result<Data, Error>] = [:], asked = 0, flying = 0
        for i in 0..<n {
            lock.lock(); while asked < n, flying < NetSource.lines, asked < i + NetSource.lines + NetSource.spare { ask() }
            while have[i] == nil, !over { lock.wait() }; let r = have.removeValue(forKey: i); let stop = over; lock.unlock()
            guard let r, !stop else { throw CancellationError() }; try autoreleasepool { try take(try r.get()) }
        }
        finished = true
        func ask() { let k = asked; asked += 1; flying += 1; let a = from + Int64(k) * P; let c = Int(min(P, to - a))
            // the callbacks start the next ones themselves: the connections must not wait for the unpacking
            DispatchQueue.global().async { self.fetch(a, c) { r in self.lock.lock(); have[k] = r; flying -= 1; self.lock.broadcast(); self.lock.unlock() } } }
    }
}

/// What a HarmonyOS is made for. Each kind has a firmware of its own on the phone, and every HarmonyOS belongs to one of them (Boxes).
enum Kind: String { case phone, pc
    /// In front of the names of its files and of what is remembered about it.
    var mark: String { self == .pc ? "pc-" : "" }
    var name: String { self == .pc ? t("Computer", "电脑版") : t("Phone", "手机版") }; var sign: String { self == .pc ? "laptopcomputer" : "iphone" } }
/// `room` while it is made, `left` what it takes afterwards (Spare), both with the beginnings of the data.
struct Offer: Identifiable { let id, name, version, models, address: String; let size: Int64; let kind: Kind; let room, left: Int64 }

/// Where update.bin lies in a package.
struct Pack { let model, version: String; let at, packed, size: Int64 }

enum Firmware {
    static let offers = [
        Offer(id: "pura70-7.0.0.107", name: "Pura 70 Pro+", version: "7.0.0.107 SP8", models: "HBN-AL00;HBN-AL10;HBN-AL80", address: "https://update.dbankcdn.com/download/data/pub_13/HWHOTA_hota_900_9/6e/v3/v8JuxUb2TBejup8P2vgrrQ/full/update_full_base.zip", size: 7_050_120_690, kind: .phone, room: 9_500_000_000, left: 9_500_000_000),
        Offer(id: "matebook-7.0.0.105", name: "MateBook Pro", version: "7.0.0.105 SP10", models: "HAD-W24", address: "https://update.dbankcdn.com/download/data/pub_13/HWHOTA_hota_900_9/b3/v3/1T3Rl5lJSrmu4ysms3HOZw/full/update_full_base.zip", size: 11_960_779_168, kind: .pc, room: 17_500_000_000, left: 13_000_000_000)]
    static func offer(_ k: Kind) -> Offer { offers.first { $0.kind == k }! }
    /// What a package is for, if that is known. The machine looks again, into the firmware itself (ios/guest/prepare.cc).
    static func kind(_ model: String) -> Kind? { let m = model.split(separator: ";"); return offers.first { o in o.models.split(separator: ";").contains { m.contains($0) } }?.kind }
    static let wanted = ["system", "chip_prod", "sys_prod", "vendor", "cust"], needed = ["system", "chip_prod", "sys_prod", "vendor"]

    /// Reads the table at the end of the zip.
    static func look(_ s: Source) throws -> Pack {
        if let n = s as? NetSource { try n.open() }
        let bad = Trouble(t("This is not a full update package.", "这不是完整的固件包。")), n = Int(min(s.size, 70000)); guard n > 22 else { throw bad }; let b = try s.read(s.size - Int64(n), n)
        guard let e = stride(from: n - 22, through: 0, by: -1).first(where: { b.u32($0) == 0x06054b50 && $0 + 22 + Int(b.u16($0 + 20)) == n }) else { throw bad }
        var size = Int64(b.u32(e + 12)), at = Int64(b.u32(e + 16))
        if size == 0xffffffff || at == 0xffffffff || b.u16(e + 10) == 0xffff { guard e >= 20, b.u32(e - 20) == 0x07064b50 else { throw bad }; let zoff = Int64(bitPattern: b.u64(e - 12)); guard zoff >= 0, zoff <= s.size - 56 else { throw bad }; let z = try s.read(zoff, 56); guard z.u32(0) == 0x06064b50 else { throw bad }; size = Int64(bitPattern: z.u64(40)); at = Int64(bitPattern: z.u64(48)) }
        guard size > 0, size < 1 << 20, at >= 0, at <= s.size - size else { throw bad }; let d = try s.read(at, Int(size)); var p = 0, info = "", big: (Int64, Int64, Int64)?
        while p + 46 <= d.count, d.u32(p) == 0x02014b50 {
            let how = d.u16(p + 10), nl = Int(d.u16(p + 28)), xl = Int(d.u16(p + 30)), cl = Int(d.u16(p + 32)); var packed = Int64(d.u32(p + 20)), plain = Int64(d.u32(p + 24)), off = Int64(d.u32(p + 42)); guard p + 46 + nl + xl + cl <= d.count else { throw bad }
            let name = String(decoding: d[p + 46 ..< p + 46 + nl], as: UTF8.self); var x = p + 46 + nl; let end = x + xl
            while x + 4 <= end { let id = d.u16(x), l = Int(d.u16(x + 2)); if id == 1 { var q = x + 4; func next(_ v: inout Int64) { if v == 0xffffffff, q + 8 <= end { v = Int64(bitPattern: d.u64(q)); q += 8 } }; next(&plain); next(&packed); next(&off) }; x += 4 + l }
            p = end + cl; guard ["update.bin", "package_info", "packageinfo.mbn"].contains(name) else { continue }
            guard off >= 0, off <= s.size - 30, packed >= 0, plain >= 0 else { throw bad }
            let h = try s.read(off, 30); guard h.u32(0) == 0x04034b50 else { throw bad }; let body = off + 30 + Int64(h.u16(26)) + Int64(h.u16(28)); guard body >= 0, body <= s.size, packed <= s.size - body else { throw Trouble(t("The package is cut off.", "固件包不完整。")) }
            if name == "update.bin" { guard how == 8 else { throw bad }; big = (body, packed, plain) } else if info.isEmpty, packed < 65536 { let raw = try s.read(body, Int(packed)); if how == 0 { info = String(decoding: raw, as: UTF8.self) } else { let z = Inflater(); var o = Data(); try z.feed(raw, last: true) { o.append($0) }; info = String(decoding: o, as: UTF8.self) } }
        }
        guard let u = big else { throw bad }; var v: [String: String] = [:]; for l in info.split(whereSeparator: \.isNewline) { if let i = l.firstIndex(of: "=") { v[l[..<i].trimmingCharacters(in: .whitespaces)] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        let c = Array(v["versionCode"] ?? ""); let ver = c.count == 8 ? [String(c[1...2]), String(c[3]), String(c[4]), String(c[5...7])].map { String(Int($0) ?? 0) }.joined(separator: ".") : String(c)
        return Pack(model: v["deviceModel"] ?? "", version: ver, at: u.0, packed: u.1, size: u.2)
    }

    struct Part { let name: String; let at, size: Int64; let sha: Data }
    /// The list at the head of update.bin. The files follow it without a gap, at the very end of update.bin.
    static func list(_ h: Data, _ whole: Int64) throws -> [Part] {
        var p = 0; while p + 4 <= h.count { let kind = h.u16(p), l = Int(h.u16(p + 2)); if kind == 5 { guard l % 87 == 0, p + 4 + l <= h.count else { break }
            var r = (0 ..< l / 87).map { k -> Part in let o = p + 4 + k * 87; let n = String(decoding: h[o ..< o + 32].prefix { $0 != 0 }, as: UTF8.self); return Part(name: n.hasPrefix("/") ? String(n.dropFirst()) : n, at: 0, size: Int64(bitPattern: h.u64(o + 47)), sha: Data(h[o + 55 ..< o + 87])) }
            guard r.allSatisfy({ $0.size >= 0 && $0.size < 1 << 40 }) else { break }; var at = whole - r.reduce(0) { $0 + $1.size }; guard at >= p + 4 + l else { break }
            for i in r.indices { r[i] = Part(name: r[i].name, at: at, size: r[i].size, sha: r[i].sha); at += r[i].size }; return r }; p += 4 + l }
        throw Trouble(t("This package has a form iOSmony does not know.", "iOSmony不认识这种格式的固件包。"))
    }

    /// Goes through the package once from front to back and writes the wanted images as DIR/NAME.img, each checked against the sum in the package. `progress` gets the bytes that are through.
    static func unpack(_ s: Source, _ p: Pack, _ kind: Kind, to dir: URL, progress: @escaping (Int64) -> Void) throws {
        let z = Inflater(); var head = Data(), plan: [Part]?, pos: Int64 = 0, used: Int64 = 0, sum = SHA256(), out: FileHandle?, got: Set<String> = []
        func give(_ b: Data) throws { // b lies at `pos`
            var b = b; while !b.isEmpty, let w = plan?.first { if pos + Int64(b.count) <= w.at { pos += Int64(b.count); return }; if pos < w.at { b = b.dropFirst(Int(w.at - pos)); pos = w.at }
                let mine = wanted.contains(w.name), n = Int(min(Int64(b.count), w.at + w.size - pos)), c = b.prefix(n)
                if mine { if out == nil { let u = dir.appendingPathComponent(kind.mark + w.name + ".part"); FileManager.default.createFile(atPath: u.path, contents: nil); out = try FileHandle(forWritingTo: u); try out!.truncate(atOffset: UInt64(w.size)); try out!.seek(toOffset: 0); sum = SHA256() }; sum.update(data: c); try out!.write(contentsOf: c) }
                b = b.dropFirst(n); pos += Int64(n); if pos == w.at + w.size { if mine { try out!.close(); out = nil; guard Data(sum.finalize()) == w.sha else { throw Trouble(t("\(w.name) arrived damaged.", "\(w.name)已损坏。")) }; let a = dir.appendingPathComponent(kind.mark + w.name + ".part"), to = dir.appendingPathComponent(kind.mark + w.name + ".img"); try? FileManager.default.removeItem(at: to); try FileManager.default.moveItem(at: a, to: to); got.insert(w.name) }; plan!.removeFirst() } } }
        defer { try? out?.close() }
        try s.parts(p.at, p.at + p.packed) { d in
            try z.feed(d) { b in
                if plan == nil { head.append(b); if head.count >= 65536 || Int64(head.count) == p.size { plan = try list(head, p.size).filter { $0.size > 0 }; let h = head; head = Data(); try give(h) } } else { try give(b) } }
            used += Int64(d.count); progress(used) }
        for n in needed where !got.contains(n) { throw Trouble(t("The package has no \(n).", "固件包中没有\(n)。")) }
    }
}

/// Raw deflate, in pieces.
final class Inflater {
    private var s = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!, dst_size: 0, src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil); private let room = 1 << 20; private let buf: UnsafeMutablePointer<UInt8>; private(set) var ended = false
    init() { buf = .allocate(capacity: room); compression_stream_init(&s, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) }
    deinit { compression_stream_destroy(&s); buf.deallocate() }
    /// `last`: nothing follows, so everything that is still held back has to come out. Taking all of the input does not mean that all of the output is there.
    func feed(_ d: Data, last: Bool = false, _ take: (Data) throws -> Void) throws {
        if ended || d.isEmpty { return }
        try d.withUnsafeBytes { (r: UnsafeRawBufferPointer) in s.src_ptr = r.bindMemory(to: UInt8.self).baseAddress!; s.src_size = r.count
            while !ended { let left = s.src_size; s.dst_ptr = buf; s.dst_size = room; let k = compression_stream_process(&s, last ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0); let n = room - s.dst_size
                if n > 0 { try take(Data(bytes: buf, count: n)) }; if k == COMPRESSION_STATUS_END { ended = true; break }
                if n == 0, left == 0 { break }; if n == 0, s.src_size == left { throw Trouble(t("The package is damaged.", "固件包已损坏。")) }; if k == COMPRESSION_STATUS_ERROR { throw Trouble(t("The package is damaged.", "固件包已损坏。")) } } }
    }
}

extension Data { // whole numbers, the lowest byte first
    func u16(_ o: Int) -> UInt16 { let i = startIndex + o; return UInt16(self[i]) | UInt16(self[i + 1]) << 8 }
    func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | UInt32(u16(o + 2)) << 16 }
    func u64(_ o: Int) -> UInt64 { UInt64(u32(o)) | UInt64(u32(o + 4)) << 32 }
}
