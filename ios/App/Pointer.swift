// The mouse of a computer's HarmonyOS. A real one (iOS gives it to apps on an iPad only; on an iPhone it makes touches of it), or the whole screen as a touchpad: on a phone much of a desktop is smaller than a finger.
import UIKit

/// The mouse as HarmonyOS has it: steps, buttons and a wheel. HarmonyOS takes the steps one to one (pointer() in ios/guest/prepare.cc).
final class Pointer {
    private unowned let m: Machine; private var at: (x: Int, y: Int)?, held = 0, rest = CGPoint.zero, turned = CGPoint.zero, pending: [Int: DispatchWorkItem] = [:]
    init(_ m: Machine) { self.m = m }
    /// To a place in HarmonyOS' picture. At first it is pushed into the corner, so that both know where it is. On reaching an edge it goes far beyond: HarmonyOS stops its pointer there, and both are at the same place again (Mouse.kt).
    func go(_ p: CGPoint) {
        let x = max(0, min(m.width - 1, Int(p.x))), y = max(0, min(m.height - 1, Int(p.y))); if at == nil { m.say("M -30000 -30000"); at = (0, 0) }; guard let a = at, a != (x, y) else { return }
        func step(_ from: Int, _ to: Int, _ last: Int) -> Int { to - from + (from == to ? 0 : to <= 0 ? -last : to >= last ? last : 0) }
        m.say("M \(step(a.x, x, m.width - 1)) \(step(a.y, y, m.height - 1))"); at = (x, y) }
    /// By some steps, as from a touchpad.
    func by(_ d: CGPoint) { at = nil; rest.x += d.x; rest.y += d.y; let x = Int(rest.x), y = Int(rest.y); guard x != 0 || y != 0 else { return }; rest.x -= CGFloat(x); rest.y -= CGFloat(y); m.say("M \(x) \(y)") }
    /// 120 is one notch.
    func wheel(_ d: CGPoint) { turned.x += d.x; turned.y += d.y; let x = Int(turned.x), y = Int(turned.y); guard x != 0 || y != 0 else { return }; turned.x -= CGFloat(x); turned.y -= CGFloat(y); m.say("W \(y) \(-x)") }
    /// The buttons that are down: 1 the left one, 2 the right one, 4 the middle one.
    func buttons(_ now: Int) {
        for i in 0 ..< 3 { let b = 1 << i; if let w = pending.removeValue(forKey: b) { w.cancel(); if (now & b) != 0, (held & b) != 0 { m.say("D \(i) 0"); held &= ~b } } }
        for i in 0 ..< 3 where (now ^ held) >> i & 1 == 1 { m.say("D \(i) \(now >> i & 1)") }; held = now
    }
    func click(_ b: Int) {
        for (k, w) in pending { w.cancel(); pending[k] = nil; buttons(held & ~k) }
        buttons(held | b)
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; self.pending[b] = nil; self.buttons(self.held & ~b) }
        pending[b] = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: w)
    }
    func release() { for w in pending.values { w.cancel() }; pending = [:]; buttons(0); at = nil }
}

/// The screen as a touchpad: one finger moves the pointer, a tap clicks, two fingers tap for the right button and turn the wheel; a tap and then a finger that stays down drags.
final class Pad {
    private let p: Pointer, scale: () -> CGFloat; private var on: [UITouch: CGPoint] = [:], began = 0.0, way: CGFloat = 0, most = 0, tapped = 0.0, drags = false
    init(_ p: Pointer, _ scale: @escaping () -> CGFloat) { self.p = p; self.scale = scale }
    func down(_ ts: Set<UITouch>, _ v: UIView) {
        let first = on.isEmpty
        for t in ts { if on.isEmpty { began = t.timestamp; way = 0; most = 0 }; on[t] = t.location(in: v); most = max(most, on.count) }
        if on.count > 1 { if drags { drags = false; p.buttons(0) } }
        else if first, let t = ts.first, t.timestamp - tapped < 0.25 { drags = true; p.buttons(1) }
    }
    func move(_ ts: Set<UITouch>, _ v: UIView) {
        var d = CGPoint.zero, dt = 0.0; for t in ts { guard let was = on[t] else { continue }; let now = t.location(in: v); d.x += now.x - was.x; d.y += now.y - was.y; dt = max(dt, t.timestamp - (last[t] ?? t.timestamp - 0.016)); last[t] = t.timestamp; on[t] = now }
        let n = CGFloat(max(1, on.count)); d.x /= n; d.y /= n; let far = hypot(d.x, d.y); way += far; guard way > 6 || drags else { return } // a tap is never quite still
        if on.count == 1 { let speed = far / CGFloat(max(0.004, dt)), k = scale() * min(2.6, 0.8 + speed / 500); p.by(CGPoint(x: d.x * k, y: d.y * k)) } else if on.count == 2 { p.wheel(CGPoint(x: d.x * 3, y: d.y * 3)) } }
    private var last: [UITouch: TimeInterval] = [:]
    func up(_ ts: Set<UITouch>) { for t in ts { guard on.removeValue(forKey: t) != nil else { continue }; last[t] = nil; guard on.isEmpty else { continue }
        if drags { drags = false; p.buttons(0) /* without a way it was the second click of two */ } else if way <= 6, t.timestamp - began < 0.3 { if most == 2 { p.click(2) } else if most == 1 { p.click(1); tapped = t.timestamp } } } }
    /// The fingers were for something else, such as the menu.
    func cancel() { on = [:]; last = [:]; drags = false; most = 0; p.release() }
}
