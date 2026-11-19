// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

#if INLY_DAILY_STANDALONE
import SwiftUI

/// Minimal stand-ins so Daily can typecheck outside the InlyHub target.
/// Not compiled into the app (`INLY_DAILY_STANDALONE` is unset there).

enum InlyPalette {
    static let mark = Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255)
    static let deep = Color(red: 77 / 255, green: 6 / 255, blue: 11 / 255)
    static let caret = Color(red: 179 / 255, green: 32 / 255, blue: 32 / 255)
    static let hot = Color(red: 199 / 255, green: 56 / 255, blue: 56 / 255)
    static let core = Color(red: 255 / 255, green: 227 / 255, blue: 224 / 255)
}

enum HubTheme {
    static let bg = Color.black
    static let fg = Color(red: 0.953, green: 0.953, blue: 0.953)
    static let muted = Color(red: 0.486, green: 0.486, blue: 0.486)
    static let dim = Color(red: 0.29, green: 0.29, blue: 0.29)
    static let mark = InlyPalette.mark
    static let caret = InlyPalette.caret
    static let markDeep = InlyPalette.deep
    static let markHot = InlyPalette.hot
    static let markCore = InlyPalette.core
    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.44)
    static let spring = Animation.spring(response: 0.46, dampingFraction: 0.86)
}

enum HubGlassKind {
    case regular, card, dock
}

enum HubHaptics {
    static func enter() {}
    static func key() {}
    static func select() {}
}

enum InlyNeonMark {
    static func draw(_ ctx: inout GraphicsContext, in size: CGSize, midWidth: CGFloat? = nil) {
        let w = size.width, h = size.height
        let mid = midWidth ?? max(1.6, min(w, h) * 0.08)
        var vertical = Path()
        vertical.move(to: CGPoint(x: w * 0.50, y: 0))
        vertical.addLine(to: CGPoint(x: w * 0.50, y: h))
        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: h))
        diagonal.addLine(to: CGPoint(x: w, y: 0))
        ctx.stroke(vertical, with: .color(InlyPalette.mark), lineWidth: mid)
        ctx.stroke(diagonal, with: .color(InlyPalette.hot), lineWidth: mid * 0.85)
    }
}

extension Font {
    static func inly(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .system(size: size, weight: weight)
    }
}

extension View {
    @ViewBuilder
    func hubGlass<S: Shape>(_ kind: HubGlassKind = .regular, in shape: S, interactive: Bool = false) -> some View {
        self.background {
            shape
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay {
                    if kind != .dock {
                        shape.fill(Color.white.opacity(0.04))
                    }
                }
        }
    }
}
#endif
