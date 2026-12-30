// Tries ios/App/Signer.swift on a Mac: hap KEYS IN OUT. What comes out is looked at by hap.py, which was written on its own.
import Foundation
func t(_ en: String, _ zh: String) -> String { en }
@main struct Try { static func main() throws { let a = CommandLine.arguments, k = try Signer.keys(URL(fileURLWithPath: a[1])), i = URL(fileURLWithPath: a[2]), o = URL(fileURLWithPath: a[3]); let x = try Signer.hap(i, o, k); print(x.bundle, x.permissions, "signed:", try Signer.Zip(i).signed, try Signer.Zip(o).signed); try Data(Signer.trust(k, [k.root]).utf8).write(to: URL(fileURLWithPath: a[1] + "/trust.txt")); print(Signer.subject(k.leaf) ?? "-") } }
