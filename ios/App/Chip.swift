import CryptoKit
import Foundation
import Security

/// The attestation keys of the machine's security chip and their certificates, as Chip.kt makes them on Android: once for each machine, on the phone, never taken from another one. The certificates are Droidmony's own and say so in every name. ios/guest/chip.h asks for them and keeps them.
enum Chip {
    static let who = "msh software attestation (not a Huawei device)"
    struct Broken: Error { let what: String }

    // the little of DER that is needed
    private static func tlv(_ tag: UInt8, _ parts: Data...) -> Data { tlv(tag, parts) }
    private static func tlv(_ tag: UInt8, _ parts: [Data]) -> Data { let n = parts.reduce(0) { $0 + $1.count }; var o = Data([tag]); if n < 128 { o.append(UInt8(n)) } else { var l = [UInt8](), k = n; while k > 0 { l.insert(UInt8(k & 255), at: 0); k >>= 8 }; o.append(128 | UInt8(l.count)); o.append(contentsOf: l) }; for p in parts { o.append(p) }; return o }
    private static func seq(_ p: Data...) -> Data { tlv(0x30, p) }
    private static func bits(_ b: Data, _ unused: UInt8 = 0) -> Data { tlv(3, Data([unused]), b) }
    private static func octets(_ b: Data) -> Data { tlv(4, b) }
    private static func oid(_ s: String) -> Data { let p = s.split(separator: ".").map { UInt64($0)! }; var o = Data(); for v in [p[0] * 40 + p[1]] + p.dropFirst(2) { var l = [UInt8(v & 127)], k = v >> 7; while k > 0 { l.insert(UInt8(k & 127) | 128, at: 0); k >>= 7 }; o.append(contentsOf: l) }; return tlv(6, o) }
    private static func time(_ d: Date) -> Data { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: "UTC"); var c = Calendar(identifier: .gregorian); c.timeZone = f.timeZone; let old = c.component(.year, from: d) < 2050; f.dateFormat = old ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'"; return tlv(old ? 0x17 : 0x18, Data(f.string(from: d).utf8)) }
    private static func name(_ cn: String) -> Data { seq(tlv(0x31, seq(oid("2.5.4.10"), tlv(12, Data(who.utf8)))), tlv(0x31, seq(oid("2.5.4.3"), tlv(12, Data(cn.utf8))))) }

    private struct Pair { let key: SecKey, size: Int, rsa: Bool, open: Data, own: Data // both as the system writes them: PKCS#1; or 04 X Y, and the same with the secret number after it
        init(rsa: Bool, _ size: Int) throws { var e: Unmanaged<CFError>?; func no(_ w: String) -> Broken { Broken(what: w + ": " + (e.map { "\($0.takeRetainedValue())" } ?? "?")) }
            guard let k = SecKeyCreateRandomKey([kSecAttrKeyType: rsa ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: size, kSecPrivateKeyAttrs: [kSecAttrIsPermanent: false]] as [CFString: Any] as CFDictionary, &e) else { throw no("a key") }
            guard let p = SecKeyCopyPublicKey(k), let a = SecKeyCopyExternalRepresentation(p, &e), let b = SecKeyCopyExternalRepresentation(k, &e) else { throw no("the bytes of a key") }; key = k; self.size = size; self.rsa = rsa; open = a as Data; own = b as Data
            if !rsa, open.count != 1 + size / 8 * 2 || own.count != open.count + size / 8 { throw Broken(what: "a key of another form") } }
        var curve: Data { oid(size > 256 ? "1.3.132.0.34" : "1.2.840.10045.3.1.7") }
        var spki: Data { seq(rsa ? seq(oid("1.2.840.113549.1.1.1"), tlv(5)) : seq(oid("1.2.840.10045.2.1"), curve), bits(open)) }
        var id: Data { Data(Insecure.SHA1.hash(data: open)) } // as OpenSSL makes it
        var how: Data { rsa ? seq(oid("1.2.840.113549.1.1.11"), tlv(5)) : seq(oid(size > 256 ? "1.2.840.10045.4.3.3" : "1.2.840.10045.4.3.2")) }
        func sign(_ d: Data) throws -> Data { var e: Unmanaged<CFError>?; guard let s = SecKeyCreateSignature(key, rsa ? .rsaSignatureMessagePKCS1v15SHA256 : size > 256 ? .ecdsaSignatureMessageX962SHA384 : .ecdsaSignatureMessageX962SHA256, d as CFData, &e) else { throw Broken(what: "a signature: " + (e.map { "\($0.takeRetainedValue())" } ?? "?")) }; return s as Data }
        /// The private key in the old forms that OpenSSL writes (PKCS#1, SEC1): the chip's software reads those.
        var old: Data { rsa ? own : seq(tlv(2, Data([1])), octets(own.suffix(size / 8)), tlv(0xa0, curve), tlv(0xa1, bits(open))) }
    }

    private static func certificate(_ cn: String, _ key: Pair, _ issuer: String, _ by: Pair, root: Bool, days: Double) throws -> Data {
        let from = Date().addingTimeInterval(-86400) /* the machine's clock may be a little behind */, yes = tlv(1, Data([255])); var serial = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0.prefix(15)) }; serial[0] = serial[0] & 0x7f | 0x40
        var ext = [seq(oid("2.5.29.19"), yes, octets(seq(yes))), seq(oid("2.5.29.15"), yes, octets(bits(Data([6]), 1))), seq(oid("2.5.29.14"), octets(octets(key.id)))]; if !root { ext.append(seq(oid("2.5.29.35"), octets(seq(tlv(0x80, by.id))))) }
        let body = seq(tlv(0xa0, tlv(2, Data([2]))), tlv(2, serial), by.how, name(issuer), seq(time(from), time(from.addingTimeInterval(days * 86400))), name(cn), key.spki, tlv(0xa3, tlv(0x30, ext)))
        return seq(body, by.how, bits(try by.sign(body)))
    }

    /// All nine, under the names that chip/root_key.c reads. The private keys of the certifying steps are thrown away, but for the one that the chip itself certifies with.
    static func make() throws -> [(String, Data)] {
        let root = try Pair(rsa: true, 2048), ca = try Pair(rsa: true, 2048), device = try Pair(rsa: true, 2048), aroot = try Pair(rsa: false, 384), aca = try Pair(rsa: false, 256), adev = try Pair(rsa: false, 256)
        let R = "msh Attestation Root", C = "msh Attestation CA", AR = "msh ECC Attestation Root", AC = "msh ECC Anonymous Attestation CA"
        return [("root.der", try certificate(R, root, R, root, root: true, days: 7300)), ("ca.der", try certificate(C, ca, R, root, root: false, days: 7200)), ("device.der", try certificate("msh Software Device", device, C, ca, root: false, days: 7200)),
            ("anon_root.der", try certificate(AR, aroot, AR, aroot, root: true, days: 7300)), ("anon_ca.der", try certificate(AC, aca, AR, aroot, root: false, days: 7200)), ("anon_dev.der", try certificate("msh Attestation Service", adev, AC, aca, root: false, days: 7200)),
            ("device.key", device.old), ("anon_ca.key", aca.old), ("anon_dev.key", adev.old)]
    }
}
