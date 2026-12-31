// chooseui.swift: the taps for choose.swift (see choose.sh).
import XCTest
final class ChooseUI: XCTestCase {
    func go(_ env: [String: String]) -> XCUIApplication { let a = XCUIApplication(); a.launchArguments = ["-AppleLanguages", "(en)"]; a.launchEnvironment = env; a.launch(); return a }
    func state(_ a: XCUIApplication) -> String { a.staticTexts["state"].label }
    func pick(_ env: [String: String]) -> String { let a = go(env); XCTAssert(a.buttons["Choose HAP or APP files…"].waitForExistence(timeout: 20)); a.buttons["Choose HAP or APP files…"].tap()
        let f = a.cells.containing(NSPredicate(format: "label BEGINSWITH 'probe'")).firstMatch; if !f.waitForExistence(timeout: 12) { for n in ["Browse", "On My iPhone", "iDroidmony", "Show"] { let b = a.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", n, n + ",")).firstMatch; if b.waitForExistence(timeout: 3), b.isHittable { b.tap() } } }
        guard f.waitForExistence(timeout: 5) else { print("SEEN", a.debugDescription.prefix(6000)); return "no file seen" }
        f.tap(); let o = a.buttons["Open"].firstMatch; if o.waitForExistence(timeout: 3), o.isEnabled { o.tap() }
        for _ in 0..<8 { if state(a).contains("probe.hap") { break }; sleep(1) }; return state(a) + (o.exists ? " | the picker is still there" : "") }
    func testDirect() { print("RESULT direct:", pick([:])) }
    func testHostedPlain() { print("RESULT hosted, without the remedy:", pick(["HOSTED": "1", "PLAIN": "1"])) }
    func testHosted() { print("RESULT hosted, with it:", pick(["HOSTED": "1"])) }
    func testPaste() { let a = go(["PASTE": "1", "HOSTED": "1"]); XCTAssert(a.buttons["Paste a copied file"].waitForExistence(timeout: 20)); a.buttons["Paste a copied file"].tap(); let s = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]; if s.waitForExistence(timeout: 4) { s.tap() }; for _ in 0..<8 { if state(a).contains("probe.hap") { break }; sleep(1) }; print("RESULT paste:", state(a)) }
    func testFolder() { let a = go([:]); XCTAssert(a.buttons["Open the HAP folder in Files"].waitForExistence(timeout: 20)); a.buttons["Open the HAP folder in Files"].tap(); let f = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp"); let up = f.wait(for: .runningForeground, timeout: 15); sleep(2); let shot = XCUIScreen.main.screenshot().pngRepresentation; try? shot.write(to: URL(fileURLWithPath: "/tmp/now.png")); print("RESULT folder:", up, f.navigationBars.allElementsBoundByIndex.map(\.identifier), f.staticTexts["HAP"].exists) }
    /// The page of the preinstalled apps: one found by its name is added, a usual one taken out, which has to be confirmed; then the same page is left without saving.
    func testApps() { let a = go(["APPS": "1"]); func open() { XCTAssert(a.buttons["picks"].waitForExistence(timeout: 20)); a.buttons["picks"].tap(); XCTAssert(a.navigationBars["Preinstalled apps"].waitForExistence(timeout: 10)) }; func kept() -> String { sleep(2); return a.staticTexts["kept"].label }
        func flip(_ n: String) { let s = a.switches.matching(NSPredicate(format: "label CONTAINS %@", n)).firstMatch; XCTAssert(s.waitForExistence(timeout: 6)); let k = s.switches.firstMatch; (k.exists ? k : s).tap() }; func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/\(n).png")) }
        open(); let f = a.searchFields.firstMatch; f.tap(); f.typeText("Mms"); flip("Mms"); shot("apps-find"); for n in ["Cancel", "close", "Close"] { let b = a.buttons.matching(identifier: n).allElementsBoundByIndex.last; if let b, b.isHittable, a.keyboards.count > 0 { b.tap(); break } }; sleep(1); shot("apps-back"); XCTAssert(a.navigationBars["Preinstalled apps"].exists, "the page is gone"); flip("Clock"); shot("apps-both"); a.buttons["Save"].firstMatch.tap(); let sure = a.buttons["Remove at the next start"].firstMatch; let asked = sure.waitForExistence(timeout: 5); shot("apps-sure"); if asked { sure.tap() }; let one = kept()
        open(); flip("Calendar"); a.buttons["Cancel"].firstMatch.tap(); print("RESULT apps: asked", asked, "|", one, "| left without saving:", kept() == one) }
}
