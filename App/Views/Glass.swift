import SwiftUI

/// Alles Glas der App läuft hier durch, damit seine Stärke an einer Stelle einstellbar ist:
/// 0 ist eine einfache, sparsame Fläche, 0,5 das übliche Glas von iOS, 1 ganz klar.
enum GlassLook {
    static func glass(_ strength: Double, touch: Bool = false, tint: Color? = nil) -> Glass {
        var g: Glass = strength > 0.55 ? .clear : .regular
        if let tint { g = g.tint(tint) } else if let shade = shade(strength) { g = g.tint(Color(red: 0.05, green: 0.05, blue: 0.08).opacity(shade)) }
        return touch ? g.interactive() : g
    }

    /// Wie stark das Glas abgedunkelt wird, damit Schrift darauf immer lesbar bleibt.
    static func shade(_ strength: Double) -> Double? {
        if strength > 0.55 { return 0.45 - (strength - 0.55) / 0.45 * 0.35 }
        return strength < 0.45 ? (0.45 - strength) / 0.45 * 0.6 : nil
    }

    static func title(_ strength: Double) -> String {
        switch strength {
        case ..<0.01: "Aus"
        case ..<0.3: "Zart"
        case ..<0.45: "Sanft"
        case ..<0.56: "Wie iOS"
        case ..<0.8: "Klar"
        default: "Kristallklar"
        }
    }
}

private struct Pane<S: Shape>: ViewModifier {
    let shape: S
    let touch: Bool
    let tint: Color?
    func body(content: Content) -> some View {
        let strength = Look.shared.glass
        if strength < 0.01 {
            content.background { shape.fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Color(white: 0.17).opacity(0.94))).stroke(.white.opacity(0.12), lineWidth: 1) }
        } else { content.glassEffect(GlassLook.glass(strength, touch: touch, tint: tint), in: shape) }
    }
}

private struct GlassButtons: ViewModifier {
    let prominent: Bool
    func body(content: Content) -> some View {
        let strength = Look.shared.glass
        if strength < 0.01 {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered).tint(.white) }
        } else if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass(GlassLook.glass(strength, touch: true))) }
    }
}

extension View {
    func pane<S: Shape>(in shape: S, touch: Bool = false, tint: Color? = nil) -> some View { modifier(Pane(shape: shape, touch: touch, tint: tint)) }
    func pane(touch: Bool = false) -> some View { modifier(Pane(shape: Capsule(), touch: touch, tint: nil)) }
    func glassButton(prominent: Bool = false) -> some View { modifier(GlassButtons(prominent: prominent)) }
}
