// Does Spare take the models out of an image in ext4, and nothing else? On a Mac: sh ios/test/spare.sh. ext4.gz is what ios/test/image.cc has written ("fill").
import Foundation
enum Test { static func main() throws {
    let u = URL(fileURLWithPath: CommandLine.arguments[1]), was = try Data(contentsOf: u), model = Data("MODEL---".utf8), keep = Data("KEEP++++".utf8), none = Data(count: 4096); var bad = 0
    func want(_ k: Bool, _ s: String) { if !k { bad += 1 }; print(k ? "good:" : "WRONG:", s) }; func room() -> Int { var s = stat(); stat(u.path, &s); return Int(s.st_blocks) * 512 }; let before = room()
    Spare.trim(u); let now = try Data(contentsOf: u); var freed = 0, other = 0, left = 0, lost = 0
    for o in stride(from: 0, to: was.count, by: 4096) { let a = was[o ..< o + 4096], b = now[o ..< o + 4096], m = a.prefix(8) == model; if a == b { if m { left += 1 } } else if b == none, m { freed += 1 } else if a.prefix(8) == keep { lost += 1 } else { other += 1 } }
    want(was.count == now.count, "as long as before"); want(freed > 1500 && left == 0, "the models: \(freed) blocks are holes, \(left) are left"); want(lost == 0 && other == 0, "nothing else has changed: \(lost) of the files, \(other) of the lists"); want(before - room() >= 6 << 20, "room: \(before >> 10) KB before, \(room() >> 10) KB now")
    Spare.trim(u); want(try Data(contentsOf: u) == now, "once more: the same")
    if CommandLine.arguments.count > 2 { let s = try Spare(URL(fileURLWithPath: CommandLine.arguments[2])); try s.folder(""); let n = s.runs.reduce(0) { $0 + $1.1 }; want(n > 0, "EROFS: \(s.runs.count) pieces, \(n * 4) KB") }
    print(bad == 0 ? "all good" : "\(bad) WRONG"); exit(bad == 0 ? 0 : 1) } }
try Test.main()
