// Gives room back that a firmware takes for what nobody can use here: HUAWEI's language model of almost 5 GB in the MateBook's (native/image.cc leaves it out on Android). The images stay as they are, but the blocks of these files become holes, which take no room.
// The folders are hidden from HarmonyOS in any case (ios/guest/prepare.cc). Whatever is not exactly as it is known here stays untouched.
import Foundation

/// An image in EROFS, as far as it takes to find the blocks of a file. The same numbers as in native/image.cc.
final class Spare {
    struct Unknown: Error { let why: String }
    private struct Node { let size: Int64, mode: UInt16, links: UInt32, layout: Int, raw: Int64, after: Int64 }
    private let f: Int32, all: Int64, meta: Int64, root: UInt64; private var part = [UInt8](repeating: 0, count: 1 << 20), at: Int64 = -1, have = 0
    private(set) var runs: [(Int64, Int64)] = [] // first block, how many

    init(_ u: URL) throws { f = open(u.path, O_RDWR | O_CLOEXEC); guard f >= 0 else { throw Unknown(why: "open: \(errno)") }; all = lseek(f, 0, SEEK_END); var b = [UInt8](repeating: 0, count: 128); let n = pread(f, &b, 128, 1024); func u32(_ o: Int) -> UInt32 { (0 ..< 4).reduce(0) { $0 | UInt32(b[o + $1]) << (8 * UInt32($1)) } }
        meta = Int64(u32(40)) << 12; root = UInt64(b[14]) | UInt64(b[15]) << 8; guard n == 128, u32(0) == 0xe0f5e1e2, b[12] == 12, u32(80) & ~1 == 0 else { close(f); throw Unknown(why: "another file system") } }
    deinit { close(f) }

    private func bytes(_ o: Int64, _ n: Int) throws -> Int { guard o >= 0, n <= 65536, o + Int64(n) <= all else { throw Unknown(why: "cut off") }; if at < 0 || o < at || o + Int64(n) > at + Int64(have) { at = o & ~4095; have = pread(f, &part, part.count, off_t(at)); guard o + Int64(n) <= at + Int64(max(0, have)) else { at = -1; throw Unknown(why: "read: \(errno)") } }; return Int(o - at) }
    private func u16(_ o: Int64) throws -> Int { let k = try bytes(o, 2); return Int(part[k]) | Int(part[k + 1]) << 8 }
    private func u32(_ o: Int64) throws -> Int64 { let k = try bytes(o, 4); return Int64(part[k]) | Int64(part[k + 1]) << 8 | Int64(part[k + 2]) << 16 | Int64(part[k + 3]) << 24 }

    private func node(_ id: UInt64) throws -> Node { guard id < UInt64(all / 32) else { throw Unknown(why: "a number that can not be") }; let o = meta + Int64(id) * 32, f = try u16(o), x = Int64(try u16(o + 2)), wide = f & 1 == 1; let size = wide ? try u32(o + 8) | u32(o + 12) << 32 : try u32(o + 8), links = wide ? try u32(o + 44) : Int64(try u16(o + 6)); guard size >= 0 else { throw Unknown(why: "a size that can not be") }
        return Node(size: size, mode: UInt16(try u16(o + 4)), links: UInt32(links), layout: f >> 1 & 7, raw: try u32(o + 16), after: o + (wide ? 64 : 32) + (x > 0 ? 12 + 4 * (x - 1) : 0)) }
    /// The names in a folder; folders are never compressed.
    private func list(_ n: Node) throws -> [String: UInt64] { guard n.mode & 0o170000 == 0o040000, n.layout == 0 || n.layout == 2, n.size < 16 << 20 else { throw Unknown(why: "a folder of another kind") }; var r: [String: UInt64] = [:], from: Int64 = 0
        while from < n.size { let room = Int(min(4096, n.size - from)), o = n.layout == 2 && from + Int64(room) == n.size && room < 4096 ? n.after : n.raw << 12 + from, k = try bytes(o, room), b = Array(part[k ..< k + room]); func w(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
            guard room >= 12, case let c = w(8) / 12, c > 0, w(8) <= room else { throw Unknown(why: "a damaged folder") }
            for i in 0 ..< c { let a = w(12 * i + 8), e = i + 1 < c ? w(12 * i + 20) : room; guard a < e, e <= room else { throw Unknown(why: "a damaged folder") }; r[String(decoding: b[a ..< e].prefix { $0 != 0 }, as: UTF8.self)] = (0 ..< 8).reduce(0) { $0 | UInt64(b[12 * i + $1]) << (8 * UInt64($1)) } }; from += Int64(room) }; return r }

    private func add(_ b: Int64, _ n: Int64 = 1) throws { guard n > 0 else { return }; guard b > 0, (b + n) << 12 <= all else { throw Unknown(why: "a block outside of the image") }; if let l = runs.last, l.0 + l.1 == b { runs[runs.count - 1].1 += n } else { runs.append((b, n)) } }
    private func file(_ n: Node) throws { if n.links > 1 || n.size == 0 { return }; if n.layout == 0 || n.layout == 2 { try add(n.raw, n.size >> 12); return }; guard n.layout == 1 || n.layout == 3 else { throw Unknown(why: "layout \(n.layout)") }
        let h = (n.after + 7) & ~7, how = try u16(h + 4), kind = try u16(h + 6); guard kind & 0xff == 0, kind >> 8 & 7 == 0, how & ~1 == 0 else { throw Unknown(why: "compression \(how) \(kind)") }; let total = (n.size + 4095) >> 12
        if n.layout == 1 { for k in 0 ..< total { let p = h + 16 + k * 8, kind = try u16(p) & 3; if kind == 3 { throw Unknown(why: "a piece of another kind") }; if kind != 2 { try add(u32(p + 4)) } }; return }
        let base = h + 8; var c4 = (32 - base % 32) / 4; if c4 == 8 { c4 = 0 }; c4 = min(c4, total); let c2 = how & 1 == 1 ? (total - c4) & ~15 : 0
        for k in 0 ..< total { var p = base, l = k, sh: Int64 = 2; if l >= c4 { p += c4 * 4; l -= c4; if l < c2 { sh = 1 } else { p += c2 * 2; l -= c2 } }; p += l << sh; let count: Int64 = sh == 2 ? 2 : 16, bits: Int64 = sh == 2 ? 16 : 14, whole = count << sh, pack = p & ~(whole - 1); let o = try bytes(pack, Int(whole))
            func one(_ q: Int64) -> (kind: Int, low: Int64) { let pos = bits * q, i = Int(pos / 8); var v: UInt32 = 0; for j in 0 ..< min(4, Int(whole) - i) { v |= UInt32(part[o + i + j]) << (8 * UInt32(j)) }; v >>= UInt32(pos & 7); return (Int(v >> 12 & 3), Int64(v & 4095)) }
            let me = (p - pack) >> sh, x = one(me); if x.kind == 2 { continue }; if x.kind == 3 { throw Unknown(why: "a piece of another kind") }; var nb: Int64 = 1, q = me; while q > 0 { q -= 1; let y = one(q); if y.kind == 2 { q -= y.low }; if q >= 0 { nb += 1 } }; let e = o + Int(whole) - 4; try add((0 ..< 4).reduce(0) { $0 | Int64(part[e + $1]) << (8 * Int64($1)) } + nb) } }
    private func tree(_ id: UInt64, _ deep: Int = 0) throws { guard deep < 20 else { throw Unknown(why: "folders without end") }; let n = try node(id); if n.mode & 0o170000 == 0o040000 { for (s, i) in try list(n) where s != "." && s != ".." { try tree(i, deep + 1) } } else if n.mode & 0o170000 == 0o100000 { try file(n) } }
    /// Notes the blocks of all files below a folder; nothing if there is no such folder.
    func folder(_ path: String) throws { var id = root; for w in path.split(separator: "/") { guard let i = try list(node(id))[String(w)] else { return }; id = i }; try tree(id) }
    /// Makes holes of what was noted; says how much that is.
    func free() -> Int64 { var n: Int64 = 0; for (b, k) in runs { var p = fpunchhole_t(fp_flags: 0, reserved: 0, fp_offset: off_t(b << 12), fp_length: off_t(k << 12)); if fcntl(f, F_PUNCHHOLE, &p) == 0 { n += k << 12 } else { print("room: \(String(cString: strerror(errno)))"); break } }; runs = []; return n }

    /// The MateBook's firmware is there: without its language models.
    static func trim(_ image: URL) { do { let s = try Spare(image); for p in ["llm", "aigc"] { try s.folder("variant/region_comm/china/ai_model/" + p) }; let n = s.runs.count; print("room: \(s.free() >> 20) MB given back, \(n) pieces") } catch { print("room: nothing given back: \(error)") } }
}
