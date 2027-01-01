// The look of the app: Liquid Glass from Apple's own SDK (SwiftUI, iOS 26 and later), and before that what iOS looked like then.
// As Apple asks (Human Interface Guidelines, Materials): glass is for what floats above the content, that is bars, the button that starts and the panel over HarmonyOS' picture, not for the content itself; bars, lists, sheets and switches are the system's own and need nothing from here.
import SwiftUI
import UIKit

/// The app's blue, for light and dark, and with more contrast where the user has asked iOS for that.
let blue = Color(UIColor { c in
    let more = c.accessibilityContrast == .high
    if c.userInterfaceStyle == .dark { return more ? UIColor(red: 0.50, green: 0.70, blue: 1, alpha: 1) : UIColor(red: 0.28, green: 0.54, blue: 0.98, alpha: 1) }
    return more ? UIColor(red: 0.02, green: 0.24, blue: 0.62, alpha: 1) : UIColor(red: 0.043, green: 0.341, blue: 0.816, alpha: 1) })

extension View {
    /// A button of glass; `main`: the one that matters most on the page.
    @ViewBuilder func glassy(_ main: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { if main { buttonStyle(.glassProminent) } else { buttonStyle(.glass) } }
        else { old(main) }
        #else
        old(main)
        #endif
    }
    @ViewBuilder private func old(_ main: Bool) -> some View { if main { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) } }

    /// Glass behind this; `live`: it answers to the finger.
    @ViewBuilder func glass<S: Shape>(_ shape: S, live: Bool = false, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { glassEffect(.regular.tint(tint).interactive(live), in: shape) }
        else { background(tint ?? .clear, in: shape).background(.ultraThinMaterial, in: shape) }
        #else
        background(tint ?? .clear, in: shape).background(.ultraThinMaterial, in: shape)
        #endif
    }

    /// A bar at the lower edge; what scrolls under it fades away.
    @ViewBuilder func lower<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { safeAreaBar(edge: .bottom, content: c) }
        else { safeAreaInset(edge: .bottom) { c().background(.bar) } }
        #else
        safeAreaInset(edge: .bottom) { c().background(.bar) }
        #endif
    }
}

/// Pieces of glass that lie close together: drawn in one go, and they flow into each other.
struct GlassGroup<C: View>: View {
    let gap: CGFloat; @ViewBuilder let c: () -> C
    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: gap, content: c) } else { c() }
        #else
        c()
        #endif
    }
}

/// The app's sign, the same outlines as in icon.svg.
struct Mark: View {
    var size: CGFloat = 84
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.918, green: 0.949, blue: 1), Color(red: 0.737, green: 0.835, blue: 0.988)], startPoint: .top, endPoint: .bottom)
            Lines().fill(LinearGradient(colors: [Color(red: 0.184, green: 0.482, blue: 0.941), Color(red: 0.039, green: 0.31, blue: 0.769)], startPoint: UnitPoint(x: 0.5, y: 0.146), endPoint: UnitPoint(x: 0.5, y: 0.838)))
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)).accessibilityHidden(true)
    }
    private struct Lines: Shape {
        func path(in r: CGRect) -> Path {
            let k = r.width / 1024; func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
            return Path { a in
                a.move(to: p(516, 281.6)); a.addCurve(to: p(629.5, 149.6), control1: p(510.7, 205.1), control2: p(555.6, 154.9)); a.addCurve(to: p(516, 281.6), control1: p(634.8, 223.6), control2: p(589.9, 276.4)); a.closeSubpath()
                a.move(to: p(244, 489.7)); a.addCurve(to: p(399.4, 285), control1: p(244, 379.4), control2: p(297.6, 285)); a.addCurve(to: p(512, 309), control1: p(447.7, 285), control2: p(466.4, 309)); a.addCurve(to: p(624.6, 285), control1: p(557.6, 309), control2: p(576.3, 285)); a.addCurve(to: p(780, 489.7), control1: p(726.4, 285), control2: p(780, 379.4)); a.addQuadCurve(to: p(748.7, 521), control: p(780, 521)); a.addLine(to: p(275.3, 521)); a.addQuadCurve(to: p(244, 489.7), control: p(244, 521)); a.closeSubpath()
                a.move(to: p(244, 590.3)); a.addQuadCurve(to: p(275.3, 559), control: p(244, 559)); a.addLine(to: p(304.7, 559)); a.addQuadCurve(to: p(336, 590.3), control: p(336, 559)); a.addArc(center: p(512, 590.3), radius: 176 * k, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true); a.addQuadCurve(to: p(719.3, 559), control: p(688, 559)); a.addLine(to: p(748.7, 559)); a.addQuadCurve(to: p(780, 590.3), control: p(780, 559)); a.addArc(center: p(512, 590.3), radius: 268 * k, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false); a.closeSubpath()
            }
        }
    }
}

/// A line of a list as in iOS' Settings: a small coloured sign, the name, and what is chosen.
struct Entry: View {
    let sign: String, colour: Color, name: String; var value = ""
    init(_ sign: String, _ colour: Color, _ name: String, _ value: String = "") { self.sign = sign; self.colour = colour; self.name = name; self.value = value }
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: sign).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).frame(width: 29, height: 29).background(colour.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).accessibilityHidden(true)
            Text(name).foregroundColor(.primary); Spacer(minLength: 8)
            if !value.isEmpty { Text(value).foregroundColor(.secondary).lineLimit(1) }
        }.contentShape(Rectangle())
    }
}

/// The head of a page or of the start page: the sign, a name, a few words.
struct Head<C: View>: View {
    let name, words: String; @ViewBuilder let more: () -> C
    var body: some View {
        VStack(spacing: 10) {
            Mark().padding(.bottom, 4); Text(name).font(.title2.bold()).multilineTextAlignment(.center)
            if !words.isEmpty { Text(words).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center) }; more()
        }.frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

/// Whether a page lies in the start page's stack, which has a way back of its own, or in a sheet, which has to be closed.
private struct Pushed: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var pushed: Bool { get { self[Pushed.self] } set { self[Pushed.self] = newValue } } }

/// The name of a page, and its way out.
struct Close: ViewModifier {
    @Environment(\.dismiss) private var dismiss; @Environment(\.pushed) private var pushed; let n: String
    func body(content: Content) -> some View {
        if pushed { content.navigationTitle(n).navigationBarTitleDisplayMode(.inline) }
        else { NavigationStack { content.navigationTitle(n).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { shut } } } }
    }
    @ViewBuilder private var shut: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { Button(role: .close) { dismiss() } } else { Button(t("Done", "完成")) { dismiss() } }
        #else
        Button(t("Done", "完成")) { dismiss() }
        #endif
    }
}
