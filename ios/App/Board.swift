// A computer's keyboard over the picture, for the HarmonyOS of the MateBook: that one shows no keyboard of its own, as on a computer. Which keys there are and what HarmonyOS is told when fingers touch them is Droidmony's (shared/src/commonMain/kotlin/Board.kt).
import SwiftUI
import UIKit

/// The kernel's number for a key, what stands on it without and with Shift, and how wide it is. The numbers from 1000 on are the keyboard's own.
struct Cap: Equatable { let code: Int, low, high: String, width: CGFloat; init(_ c: Int, _ l: String, _ h: String? = nil, _ w: CGFloat = 1) { code = c; low = l; high = h ?? l; width = w }; var letter: Bool { low.count == 1 && ("a"..."z").contains(low) } }

/// Shift, Ctrl and Alt can be held with one finger while another types, or tapped: then they count for the next key. Shift tapped twice stays. HarmonyOS never hears of them alone, as a lone Shift changes the language of the input there; a key of its own does that.
final class Board {
    static let ctrl = 29, shift = 42, alt = 56, meta = 125, fn = 1000, language = 1002; private static let held: Set<Int> = [ctrl, shift, alt, meta]
    private static func row(_ first: Int, _ low: String, _ high: String? = nil) -> [Cap] { zip(low, high ?? low.uppercased()).enumerated().map { Cap(first + $0, String($1.0), String($1.1)) } }
    /// 15 keys wide.
    static func rows(_ fn: Bool) -> [[Cap]] { [
        fn ? [Cap(1, "Esc")] + (1...12).map { Cap($0 < 11 ? 58 + $0 : 76 + $0, "F\($0)") } + [Cap(102, "Home"), Cap(107, "End")] : [Cap(1, "Esc"), Cap(41, "`", "~")] + row(2, "1234567890", "!@#$%^&*()") + row(12, "-=", "_+") + [Cap(14, "⌫")],
        [Cap(15, "Tab", nil, 1.5)] + row(16, "qwertyuiop") + row(26, "[]", "{}") + [Cap(43, "\\", "|", 1.5)],
        [Cap(language, "中/A", nil, 1.75)] + row(30, "asdfghjkl") + row(39, ";'", ":\"") + [Cap(28, "↵", nil, 2.25)],
        [Cap(shift, "⇧", nil, 2)] + row(44, "zxcvbnm") + row(51, ",./", "<>?") + [Cap(shift, "⇧"), Cap(103, "↑"), Cap(111, "Del")],
        [Cap(ctrl, "Ctrl", nil, 1.5), Cap(Board.fn, "Fn", nil, 1.25), Cap(meta, "Win", nil, 1.25), Cap(alt, "Alt", nil, 1.25), Cap(57, " ", nil, 6.75), Cap(105, "←"), Cap(108, "↓"), Cap(106, "→")]] }
    static func total(_ r: [Cap]) -> CGFloat { r.reduce(0) { $0 + $1.width } }
    /// The key at a place (0 to 1 across and down); beside a short row it is the nearest one, so that no touch is lost.
    static func at(_ rows: [[Cap]], _ x: CGFloat, _ y: CGFloat) -> Cap { let r = rows[max(0, min(rows.count - 1, Int(y * CGFloat(rows.count))))], all = rows.map(total).max()!; var from = (all - total(r)) / 2; for k in r { from += k.width; if x * all < from { return k } }; return r.last! }

    private let send: (Int, Bool) -> Void; init(_ s: @escaping (Int, Bool) -> Void) { send = s }
    private(set) var fn = false, locked = false; private var next: [Int] = [] // tapped: for the next key; `locked`: Shift for all that follow
    private var fingers: [AnyHashable: Int] = [:], used: Set<AnyHashable> = [] // held by a finger, and whether a key was typed with it
    private var typed: [AnyHashable: Int] = [:], told: [Int] = [] // the other keys that are down; the held ones HarmonyOS knows of
    func on(_ c: Int) -> Bool { fingers.values.contains(c) || next.contains(c) || c == Board.shift && locked || c == Board.fn && fn }
    var upper: Bool { on(Board.shift) }
    func down(_ c: Int) -> Bool { typed.values.contains(c) }

    func press(_ finger: AnyHashable, _ k: Cap) {
        if k.code == Board.fn { fn.toggle() } else if k.code == Board.language { if typed.isEmpty { drop([]); alone(Board.shift) } } else if Board.held.contains(k.code) { if !fingers.values.contains(k.code) { fingers[finger] = k.code } } else if !typed.values.contains(k.code) {
            var w = Array(Set(fingers.values).union(next)); if locked, !w.contains(Board.shift) { w.append(Board.shift) }; drop(w); for m in w.sorted() where !told.contains(m) { told.append(m); send(m, true) }; used.formUnion(fingers.keys); next = []; typed[finger] = k.code; send(k.code, true) } }
    func lift(_ finger: AnyHashable) {
        if let c = typed.removeValue(forKey: finger) { send(c, false); if typed.isEmpty { drop(Array(fingers.values)) } }
        guard let m = fingers.removeValue(forKey: finger) else { return }; if used.remove(finger) != nil { if let i = told.firstIndex(of: m) { told.remove(at: i); send(m, false) }; return }
        if m == Board.meta { alone(m) } else if let i = next.firstIndex(of: m) { next.remove(at: i); if m == Board.shift { locked = true } else { alone(m) } /* Ctrl or Alt twice: the key by itself */ } else if m == Board.shift, locked { locked = false } else { next.append(m) } }
    /// Nothing is pressed any more.
    func reset() { for c in typed.values { send(c, false) }; typed = [:]; fingers = [:]; used = []; drop([]); next = []; locked = false }
    private func alone(_ m: Int) { if told.contains(m) { return }; send(m, true); send(m, false) }
    private func drop(_ but: [Int]) { for m in told where !but.contains(m) { send(m, false) }; told.removeAll { !but.contains($0) } }
}

/// Draws the keyboard and takes its touches; beside it all of them go to HarmonyOS as always. Its bar moves it up and down, the arrow puts it away.
final class BoardView: UIView {
    private let board: Board, hide: () -> Void; private var rows = Board.rows(false), under: [UITouch: Cap] = [:], mover: UITouch?, leaving: UITouch?, from: CGFloat = 0, was: CGFloat = 0; private let bar: CGFloat = 26, tick = UIImpactFeedbackGenerator(style: .light)
    /// Where it is: 0 at the lower edge, 1 at the upper one.
    private var lift: CGFloat = CGFloat(UserDefaults.standard.double(forKey: "boardLift")); private var frame_ = CGRect.zero
    init(_ m: Machine, _ hide: @escaping () -> Void) { board = Board { c, on in m.key(c, on) }; self.hide = hide; super.init(frame: .zero); isOpaque = false; backgroundColor = .clear; isMultipleTouchEnabled = true; contentMode = .redraw; isAccessibilityElement = true; accessibilityLabel = t("Keyboard", "键盘"); accessibilityTraits = .allowsDirectInteraction }
    required init(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); place() }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); place() }
    private func place() { let side = max(12, Turner.hole), top = max(8, safeAreaInsets.top), bottom = max(8, safeAreaInsets.bottom), w = min(max(120, bounds.width - 2 * side), 860), h = min(bounds.height * 0.58, w * 0.36), span = max(0, bounds.height - h - top - bottom); frame_ = CGRect(x: (bounds.width - w) / 2, y: top + span * (1 - max(0, min(1, lift))), width: w, height: h); setNeedsDisplay() }
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { frame_.contains(p) }
    private var keys: CGRect { CGRect(x: frame_.minX + 6, y: frame_.minY + bar, width: frame_.width - 12, height: frame_.height - bar - 6) }

    override func draw(_ r: CGRect) {
        UIColor(white: 0.09, alpha: 0.9).setFill(); UIBezierPath(roundedRect: frame_, cornerRadius: 20).fill(); let quiet = UIColor(white: 1, alpha: 0.45); quiet.setFill(); UIBezierPath(roundedRect: CGRect(x: frame_.midX - 22, y: frame_.minY + bar / 2 - 2, width: 44, height: 4), cornerRadius: 2).fill()
        let x = frame_.maxX - 32, y = frame_.minY + bar / 2, a = UIBezierPath(); a.move(to: CGPoint(x: x - 7, y: y - 3)); a.addLine(to: CGPoint(x: x, y: y + 4)); a.addLine(to: CGPoint(x: x + 7, y: y - 3)); a.lineWidth = 2.5; a.lineCapStyle = .round; a.lineJoinStyle = .round; quiet.setStroke(); a.stroke()
        let k = keys, high = k.height / CGFloat(rows.count), unit = k.width / rows.map(Board.total).max()!, size = min(high * 0.44, 19)
        for (n, r) in rows.enumerated() { var x = k.midX - Board.total(r) * unit / 2; for c in r {
            let b = CGRect(x: x + 2, y: k.minY + CGFloat(n) * high + 2, width: c.width * unit - 4, height: high - 4); x += c.width * unit; let on = board.on(c.code) || under.values.contains(c), special = c.low.count > 1 || "⌫↵⇧←↑→↓".contains(c.low)
            (on ? UIColor(red: 0.25, green: 0.52, blue: 1, alpha: 1) : UIColor(white: special ? 0.2 : 0.29, alpha: 0.95)).setFill(); UIBezierPath(roundedRect: b, cornerRadius: min(7, b.height * 0.25)).fill()
            func text(_ s: String, _ size: CGFloat, _ colour: UIColor, _ mid: CGPoint) { let q = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: colour]), z = q.size(); q.draw(at: CGPoint(x: mid.x - z.width / 2, y: mid.y - z.height / 2)) }
            text(board.upper ? c.high : c.low, c.low.count > 1 ? size * 0.7 : size, .white, CGPoint(x: b.midX, y: b.midY)); if !c.letter, c.high != c.low, !board.upper, b.width > 24 { text(c.high, size * 0.55, UIColor(white: 1, alpha: 0.55), CGPoint(x: b.maxX - 8, y: b.minY + 7)) }
            if c.code == Board.shift, board.locked { UIColor.white.setFill(); UIBezierPath(roundedRect: CGRect(x: b.midX - 7, y: b.maxY - 6, width: 14, height: 2), cornerRadius: 1).fill() } } }
    }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts { let p = t.location(in: self); if p.y < keys.minY { if p.x > frame_.maxX - 64 { leaving = t } else if mover == nil { mover = t; from = p.y; was = lift }; continue }
        let c = Board.at(rows, (p.x - keys.minX) / keys.width, (p.y - keys.minY) / keys.height); under[t] = c; tick.impactOccurred(); board.press(t, c); if c.code == Board.fn { rows = Board.rows(board.fn) } }; setNeedsDisplay() }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) { guard let m = mover, ts.contains(m) else { return }; let span = max(1, bounds.height - frame_.height - max(8, safeAreaInsets.top) - max(8, safeAreaInsets.bottom)); lift = max(0, min(1, was + (from - m.location(in: self).y) / span)); place() }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts { if t == mover { mover = nil; UserDefaults.standard.set(Double(lift), forKey: "boardLift") }; if t == leaving { leaving = nil; if t.location(in: self).y < keys.minY { board.reset(); hide() } }; if under.removeValue(forKey: t) != nil { board.lift(t) } }; setNeedsDisplay() }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { mover = nil; leaving = nil; under = [:]; board.reset(); setNeedsDisplay() }
    override func willMove(toWindow w: UIWindow?) { super.willMove(toWindow: w); if w == nil { under = [:]; board.reset() } }
}
struct BoardBox: UIViewRepresentable { let machine: Machine, hide: () -> Void; func makeUIView(context: Context) -> UIView { BoardView(machine, hide) }; func updateUIView(_ u: UIView, context: Context) {} }

/// Which way up the app stands. It is upright, but for a computer's HarmonyOS, which lies on its side.
final class Turner: NSObject, UIApplicationDelegate {
    private static var lies = false
    static var onBackground: (() -> Void)?
    func applicationDidEnterBackground(_ a: UIApplication) { Turner.onBackground?() }
    func application(_ a: UIApplication, supportedInterfaceOrientationsFor w: UIWindow?) -> UIInterfaceOrientationMask { Turner.lies ? .landscape : UIDevice.current.userInterfaceIdiom == .pad ? [.portrait, .portraitUpsideDown] : .portrait }
    private static var windows: [UIWindow] { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows) }
    static func lie() { lies = true; for w in windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations(); w.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { print("turning: \($0.localizedDescription)") } } }
    /// What the camera hole takes at the screen's short edge. Upright it is at the top, and the corners are as round as that.
    static var hole: CGFloat { let n = windows.map { max($0.safeAreaInsets.top, $0.safeAreaInsets.left, $0.safeAreaInsets.right) }.max() ?? 0; return n > 30 ? n : 0 }
}
/// What lies on its side. Where iOS does not turn the app (LiveContainer can forbid it), the picture is turned in it.
struct Lying<C: View>: View {
    let on: Bool; @ViewBuilder let c: () -> C; @State private var late = false
    var body: some View { GeometryReader { g in let turn = on && late && g.size.width < g.size.height; c().frame(width: turn ? g.size.height : g.size.width, height: turn ? g.size.width : g.size.height).rotationEffect(.degrees(turn ? 90 : 0)).position(x: g.size.width / 2, y: g.size.height / 2) }.ignoresSafeArea().onAppear { if on { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { late = true } } } }
}
