import SwiftUI

/// Shared geometry for the two-stroke mark used everywhere in the app.
/// Both strokes share one exact midpoint at the frame center. The vertical
/// runs the full height; the diagonal runs corner to corner, side to side.
/// In-app marks keep a crisp tapered core (no edge fade). The app icon is a
/// separate raster with faded ends, generated from this same geometry.
enum InlyNeonMark {
    /// Full-span diagonal, y-down, bottom-left to top-right.
    static let rise: CGFloat = -1
    static let run: CGFloat = 1
    static let crossing = CGPoint(x: 0.50, y: 0.50)

    /// Degrees from +x, y-down. Used by the home header animation.
    static var diagonalDegrees: CGFloat { atan2(rise, run) * 180 / .pi }

    /// Vertical length of the upright stroke, in unit space (full frame).
    static var verticalLength: CGFloat { 1 }

    static var diagonalLength: CGFloat { hypot(run, rise) }

    static var v0: CGPoint { CGPoint(x: 0.50, y: 0) }
    static var v1: CGPoint { CGPoint(x: 0.50, y: 1) }
    static var d0: CGPoint { CGPoint(x: 0, y: 1) }
    static var d1: CGPoint { CGPoint(x: 1, y: 0) }

    /// Shared palette — #8B0D16, shaded toward black from #C1121F.
    static var crimson: Color { InlyPalette.mark }
    static var deep: Color { InlyPalette.deep }
    // Ry, Dec 1 2026: Inly's logo has no white. The core is Inly Red #690008, like the app icon.
    static var core: Color { InlyPalette.mark }
    static var hot: Color { InlyPalette.hot }

    static func tapered(_ a: CGPoint, _ b: CGPoint, midWidth: CGFloat, t0: CGFloat = 0, t1: CGFloat = 1) -> Path {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(hypot(dx, dy), 0.0001)
        let nx = -dy / len, ny = dx / len
        let lo = min(max(t0, 0), 1)
        let hi = min(max(t1, lo + 0.0008), 1)
        let steps = max(8, Int(ceil(28 * (hi - lo))))
        var right: [CGPoint] = []
        var left: [CGPoint] = []
        right.reserveCapacity(steps + 1)
        left.reserveCapacity(steps + 1)
        for i in 0...steps {
            let t = lo + (hi - lo) * CGFloat(i) / CGFloat(steps)
            let env = pow(sin(.pi * t), 0.85)
            let hw = midWidth * 0.5 * env
            let x = a.x + dx * t
            let y = a.y + dy * t
            right.append(CGPoint(x: x + nx * hw, y: y + ny * hw))
            left.append(CGPoint(x: x - nx * hw, y: y - ny * hw))
        }
        var p = Path()
        p.move(to: right[0])
        for pt in right { p.addLine(to: pt) }
        for pt in left.reversed() { p.addLine(to: pt) }
        p.closeSubpath()
        return p
    }

    /// Layered glow: a wide soft deep-crimson bloom, a tight inner glow,
    /// a heavier tapered body, and a hot core along the line. Two blur
    /// layers so pull-to-refresh stays smooth at 60 fps. No edge fade.
    static func stroke(_ ctx: inout GraphicsContext, from a: CGPoint, to b: CGPoint, midWidth: CGFloat, glow: CGFloat = 1, t0: CGFloat = 0, t1: CGFloat = 1) {
        let g = max(glow, 0)
        // Glow scale may lift bloom opacity a little in a dark room; the blur radius never grows, so there is no halo.
        let bloom = 0.62 + 0.06 * max(0, InlyPaletteResolver.glowScale - 1) / 0.08
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: midWidth * 4.6 * g))
            layer.fill(tapered(a, b, midWidth: midWidth * 4.2 * g, t0: t0, t1: t1), with: .color(deep.opacity(bloom)))
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: midWidth * 0.72 * g))
            layer.fill(tapered(a, b, midWidth: midWidth * 1.55, t0: t0, t1: t1), with: .color(crimson.opacity(0.95)))
        }
        ctx.fill(tapered(a, b, midWidth: midWidth, t0: t0, t1: t1), with: .color(crimson))
        ctx.fill(tapered(a, b, midWidth: midWidth * 0.48, t0: t0, t1: t1), with: .color(hot.opacity(0.88)))
        ctx.fill(tapered(a, b, midWidth: midWidth * 0.28, t0: t0, t1: t1), with: .color(core.opacity(0.96)))
    }

    static func draw(_ ctx: inout GraphicsContext, in size: CGSize, midWidth: CGFloat? = nil) {
        let w = size.width, h = size.height
        let s = min(w, h)
        let mw = midWidth ?? max(1.7, s * 0.050)
        let a1 = CGPoint(x: v0.x * w, y: v0.y * h)
        let b1 = CGPoint(x: v1.x * w, y: v1.y * h)
        let a2 = CGPoint(x: d0.x * w, y: d0.y * h)
        let b2 = CGPoint(x: d1.x * w, y: d1.y * h)
        stroke(&ctx, from: a1, to: b1, midWidth: mw)
        stroke(&ctx, from: a2, to: b2, midWidth: mw)
        let cx = CGPoint(x: crossing.x * w, y: crossing.y * h)
        let spark = max(0.65, s * 0.0115)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: spark * 1.35))
            layer.fill(
                Path(ellipseIn: CGRect(x: cx.x - spark * 2.1, y: cx.y - spark * 2.1, width: spark * 4.2, height: spark * 4.2)),
                with: .color(crimson.opacity(0.8))
            )
        }
        ctx.fill(
            Path(ellipseIn: CGRect(x: cx.x - spark * 0.72, y: cx.y - spark * 0.72, width: spark * 1.44, height: spark * 1.44)),
            with: .color(core)
        )
    }

    #if !INLY_ADMIN
    /// 271059 (Ry: "the Inly logo itself is the indicator: heavier, richer, crisp"). The public breathing mark:
    /// heavy solid #690008 strokes with crisp edges (no wide blur bloom, which read as a soft glow). The unfilled part
    /// of each stroke is drawn as a fine #690008 outline, so the full logo is always there; crimson fills solid along
    /// both strokes from the crossing out as the phase runs. `light` (0...1) only adds a tight halo of the same red.
    static func drawBreathingHeavy(_ ctx: inout GraphicsContext, in size: CGSize, fill: CGFloat, light: CGFloat) {
        let w = size.width, h = size.height
        let s = min(w, h)
        let mw = max(4, s * 0.105)
        let red = InlyCrimson.brand
        let a1 = CGPoint(x: v0.x * w, y: v0.y * h), b1 = CGPoint(x: v1.x * w, y: v1.y * h)
        let a2 = CGPoint(x: d0.x * w, y: d0.y * h), b2 = CGPoint(x: d1.x * w, y: d1.y * h)
        let t = min(max(fill, 0), 1)
        let lo = 0.5 * (1 - t), hi = 0.5 * (1 + t)
        let outline = StrokeStyle(lineWidth: max(1, s * 0.006), lineJoin: .round)
        for (a, b) in [(a1, b1), (a2, b2)] {
            ctx.stroke(tapered(a, b, midWidth: mw), with: .color(red), style: outline)
        }
        guard t > 0.004 else { return }
        let l = min(max(light, 0), 1)
        if l > 0.01 {
            ctx.drawLayer { layer in
                layer.opacity = 0.55 * l
                layer.addFilter(.blur(radius: mw * 0.45))
                for (a, b) in [(a1, b1), (a2, b2)] { layer.fill(tapered(a, b, midWidth: mw * 1.25, t0: lo, t1: hi), with: .color(red)) }
            }
        }
        for (a, b) in [(a1, b1), (a2, b2)] {
            ctx.fill(tapered(a, b, midWidth: mw, t0: lo, t1: hi), with: .color(red))
        }
    }
    #endif

    /// Breathing indicator: a dim full-span track, then crimson filling from the
    /// crossing out along both strokes. `fill` is 0...1 for the current phase.
    /// `pulse` brightens the crossing (used on Hold). No edge fade.
    static func drawBreathing(_ ctx: inout GraphicsContext, in size: CGSize, fill: CGFloat, glow: CGFloat, pulse: CGFloat = 1) {
        let w = size.width, h = size.height
        let s = min(w, h)
        let mw = max(2.2, s * 0.050)
        let a1 = CGPoint(x: v0.x * w, y: v0.y * h)
        let b1 = CGPoint(x: v1.x * w, y: v1.y * h)
        let a2 = CGPoint(x: d0.x * w, y: d0.y * h)
        let b2 = CGPoint(x: d1.x * w, y: d1.y * h)
        let t = min(max(fill, 0), 1)
        let lo = 0.5 * (1 - t)
        let hi = 0.5 * (1 + t)
        // Dim complete mark so the geometry never disappears.
        stroke(&ctx, from: a1, to: b1, midWidth: mw * 0.92, glow: 0.28 * glow)
        stroke(&ctx, from: a2, to: b2, midWidth: mw * 0.92, glow: 0.28 * glow)
        if t > 0.004 {
            stroke(&ctx, from: a1, to: b1, midWidth: mw, glow: glow, t0: lo, t1: hi)
            stroke(&ctx, from: a2, to: b2, midWidth: mw, glow: glow, t0: lo, t1: hi)
        }
        let cx = CGPoint(x: crossing.x * w, y: crossing.y * h)
        let spark = max(0.8, s * 0.013) * (0.85 + 0.45 * pulse)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: spark * 1.5))
            layer.fill(
                Path(ellipseIn: CGRect(x: cx.x - spark * 2.2, y: cx.y - spark * 2.2, width: spark * 4.4, height: spark * 4.4)),
                with: .color(crimson.opacity(0.55 + 0.35 * pulse))
            )
        }
        let hotR = spark * 0.7
        ctx.fill(
            Path(ellipseIn: CGRect(x: cx.x - hotR, y: cx.y - hotR, width: hotR * 2, height: hotR * 2)),
            with: .color(core.opacity(0.85 + 0.15 * pulse))
        )
    }
}

/// The Inly logo everywhere in the app: the v3.1 app-icon mark (no white crossing, faded
/// ends), rendered from the icon's own geometry by render_inapp_logo_v3_1.py. Inly Admin uses
/// the admin icon's mirrored mark (diagonal top-left to bottom-right).
struct InlyAppLogo: View {
    var body: some View {
        Image(Self.assetName)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .scaledToFit()
            .accessibilityHidden(true)
    }

    static var assetName: String {
        #if INLY_ADMIN
        "InlyLogoAdmin"
        #else
        "InlyLogo"
        #endif
    }

    /// Degrees of the logo's diagonal (y-down), for the animated home-header strokes.
    static var diagonalDegrees: CGFloat {
        #if INLY_ADMIN
        -InlyNeonMark.diagonalDegrees
        #else
        InlyNeonMark.diagonalDegrees
        #endif
    }
}

/// Kept for existing call sites (lock screen, companion, menu): now the app-icon logo.
struct TwoStrokeLogo: View {
    var body: some View {
        InlyAppLogo()
    }
}

struct LuvMark: View {
    var heavy = false
    var body: some View {
        Image("LogoLUVv2")
            .resizable()
            .scaledToFit()
            .frame(width: heavy ? 44 : 40, height: heavy ? 22 : 20)
            .opacity(heavy ? 1 : 0.92)
            .accessibilityHidden(true)
    }
}

struct HomeMark: View {
    var heavy = false
    var size: CGFloat = 26
    var body: some View {
        Image(systemName: heavy ? "house.fill" : "house")
            .font(.system(size: size, weight: heavy ? .medium : .regular))
            .symbolRenderingMode(.monochrome)
            .accessibilityHidden(true)
    }
}

struct HerMark: View {
    var heavy = false
    var body: some View {
        Image("LogoH3rv2")
            .resizable()
            .scaledToFit()
            .frame(width: heavy ? 30 : 26, height: heavy ? 24 : 22)
            .opacity(heavy ? 1 : 0.92)
            .accessibilityHidden(true)
    }
}

#if INLY_ADMIN
/// Admin only. The public Hub draws Bloodbook and REDROOM with Marketing's red-only v2 marks (LogoBloodbookv2,
/// LogoREDROOMv2). Admin's frozen Panes.swift (PublicFrozenNav-20261119, never edited) still
/// draws this twin mark, so it stays compiled there.
/// Folded monogram (a letter and its mirror, sharing the spine). Drawn as
/// SwiftUI Shapes at native scale — no Canvas, blur, shadow, or scaleEffect
/// — so the edges stay crisp on @2x and @3x.
struct TwinMark: View {
    var letter: Character
    var heavy = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let rawW: CGFloat = heavy ? 30 : 26
        let rawH: CGFloat = heavy ? 22 : 20
        let w = snap(rawW)
        let h = snap(rawH)
        ZStack {
            TwinLetterShape(letter: letter)
                .fill(style: FillStyle(eoFill: true))
            TwinLetterShape(letter: letter, mirrored: true)
                .fill(style: FillStyle(eoFill: true))
        }
        .frame(width: w, height: h)
        .accessibilityHidden(true)
    }

    private func snap(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded() / scale
    }
}

private struct TwinLetterShape: Shape, Sendable {
    var letter: Character
    var mirrored: Bool = false

    nonisolated func path(in rect: CGRect) -> Path {
        let s = rect.height / 22
        // Letter is designed in a 22-tall unit box. The spine sits on the
        // view's horizontal center; `mirrored` flips it onto the left half
        // in path space so we never scale the view.
        let t = CGAffineTransform(translationX: rect.midX, y: rect.minY)
            .scaledBy(x: mirrored ? -s : s, y: s)
        return (letter == "R" ? rPath() : bPath()).applying(t)
    }

    nonisolated private func bPath() -> Path {
        var p = Path()
        p.addPath(Path(roundedRect: CGRect(x: 0, y: 1.4, width: 2.15, height: 19.2), cornerRadius: 0))
        p.move(to: CGPoint(x: 2.15, y: 1.4))
        p.addLine(to: CGPoint(x: 8.1, y: 1.4))
        p.addCurve(to: CGPoint(x: 14.3, y: 6.5), control1: CGPoint(x: 12.5, y: 1.4), control2: CGPoint(x: 14.3, y: 3.6))
        p.addCurve(to: CGPoint(x: 10.2, y: 10.7), control1: CGPoint(x: 14.3, y: 8.8), control2: CGPoint(x: 12.8, y: 10.3))
        p.addCurve(to: CGPoint(x: 15.1, y: 16.5), control1: CGPoint(x: 13.5, y: 11.2), control2: CGPoint(x: 15.1, y: 13.4))
        p.addCurve(to: CGPoint(x: 8, y: 20.6), control1: CGPoint(x: 15.1, y: 19.6), control2: CGPoint(x: 12.6, y: 20.6))
        p.addLine(to: CGPoint(x: 2.15, y: 20.6))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 4.1, y: 3.6, width: 6.2, height: 5.2), cornerSize: CGSize(width: 2.4, height: 2.4))
        p.addRoundedRect(in: CGRect(x: 4.1, y: 12.6, width: 6.8, height: 5.6), cornerSize: CGSize(width: 2.6, height: 2.6))
        return p
    }

    nonisolated private func rPath() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 1.4))
        p.addLine(to: CGPoint(x: 8.3, y: 1.4))
        p.addCurve(to: CGPoint(x: 14.6, y: 6.7), control1: CGPoint(x: 12.7, y: 1.4), control2: CGPoint(x: 14.6, y: 3.7))
        p.addCurve(to: CGPoint(x: 9.1, y: 11.3), control1: CGPoint(x: 14.6, y: 9.6), control2: CGPoint(x: 12.6, y: 11.2))
        p.addLine(to: CGPoint(x: 15.6, y: 20.6))
        p.addLine(to: CGPoint(x: 12.3, y: 20.6))
        p.addLine(to: CGPoint(x: 6.5, y: 12.2))
        p.addLine(to: CGPoint(x: 2.15, y: 12.2))
        p.addLine(to: CGPoint(x: 2.15, y: 20.6))
        p.addLine(to: CGPoint(x: 0, y: 20.6))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 4.1, y: 3.6, width: 6.4, height: 5.4), cornerSize: CGSize(width: 2.4, height: 2.4))
        return p
    }
}
#endif

struct LuvGlyph: View {
    var kind: LuvPick
    var heavy = false
    /// Canvas strokes ignore `.foregroundStyle`, so the color has to be passed in.
    var color: Color = .primary
    var body: some View {
        Canvas { ctx, size in
            let w = heavy ? 1.9 : 1.35
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            switch kind {
            case .a:
                let r = min(size.width, size.height) * 0.33
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color), style: StrokeStyle(lineWidth: w))
            case .b:
                var top = Path(); top.move(to: CGPoint(x: 5, y: 8)); top.addLine(to: CGPoint(x: 17, y: 8))
                var bot = Path(); bot.move(to: CGPoint(x: 5, y: 14)); bot.addLine(to: CGPoint(x: 17, y: 14))
                let s = size.width / 22
                var t = CGAffineTransform(scaleX: s, y: s)
                ctx.stroke(top.applying(t), with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
                ctx.stroke(bot.applying(t), with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
            case .c:
                var p = Path()
                p.move(to: CGPoint(x: 11, y: 3.2))
                p.addLine(to: CGPoint(x: 18.4, y: 11))
                p.addLine(to: CGPoint(x: 11, y: 18.8))
                p.addLine(to: CGPoint(x: 3.6, y: 11))
                p.closeSubpath()
                let s = size.width / 22
                ctx.stroke(p.applying(CGAffineTransform(scaleX: s, y: s)), with: .color(color), style: StrokeStyle(lineWidth: w, lineJoin: .round))
            }
        }
        .frame(width: heavy ? 22 : 20, height: heavy ? 22 : 20)
        .accessibilityHidden(true)
    }
}

#if !INLY_ADMIN
struct SettingsMark: View {
    var body: some View {
        VStack(spacing: 5) {
            cap(offset: 0.28)
            cap(offset: 0.68)
            cap(offset: 0.46)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func cap(offset: CGFloat) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary).frame(height: 1.5)
                Circle().fill(.primary).frame(width: 6, height: 6)
                    .offset(x: g.size.width * offset - 3)
            }
        }
        .frame(height: 6)
    }
}

struct SingleU: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 1.2, y: 1.4))
            p.addLine(to: CGPoint(x: 1.2, y: 7.6))
            p.addCurve(to: CGPoint(x: 5, y: 11.4), control1: CGPoint(x: 1.2, y: 10.2), control2: CGPoint(x: 2.9, y: 11.4))
            p.addCurve(to: CGPoint(x: 8.8, y: 7.6), control1: CGPoint(x: 7.1, y: 11.4), control2: CGPoint(x: 8.8, y: 10.2))
            p.addLine(to: CGPoint(x: 8.8, y: 1.4))
        }
        .stroke(.primary, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
        .frame(width: 10, height: 14)
        .accessibilityHidden(true)
    }
}

struct HerFenceField: View {
    var body: some View {
        Canvas { ctx, size in
            let xs: [CGFloat] = [0.1625, 0.3875, 0.6125, 0.8375]
            for x in xs {
                var p = Path()
                p.move(to: CGPoint(x: x * size.width, y: size.height * 0.05))
                p.addLine(to: CGPoint(x: x * size.width, y: size.height * 0.95))
                ctx.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 3.2, lineCap: .square))
            }
            for y: CGFloat in [0.35, 0.65] {
                var p = Path()
                p.move(to: CGPoint(x: size.width * 0.06, y: y * size.height))
                p.addLine(to: CGPoint(x: size.width * 0.94, y: y * size.height))
                ctx.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 3.2, lineCap: .square))
            }
        }
        .aspectRatio(320 / 220, contentMode: .fit)
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }
}
#endif
