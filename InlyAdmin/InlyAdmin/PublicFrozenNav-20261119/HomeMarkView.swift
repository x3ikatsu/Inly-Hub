import SwiftUI

/// Feed header mark, ported from `src/components/hub/home-mark.tsx`.
/// At rest: the crossed Inly logo at the top of Home.
/// On pull: the two thin strokes flatten into one horizontal glowing line (`flat` 0...1).
/// While refreshing (`pulse`): that line pulses and emits small red sparks.
/// When the refresh ends, the line springs back into the cross and the pulse stops.
/// Reduce Motion: the crossed logo stays put; a simple fade marks the refresh. No sparks.
struct HomeMarkView: View {
    var flat: CGFloat = 0
    var live: Bool = false
    var pulse: Bool = false
    var hidden: Bool = false
    var entering: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shownFlat: CGFloat = reduceMotion ? 0 : min(max(flat, 0), 1)
        let sparksOn = pulse && !reduceMotion
        ZStack {
            stage(flat: shownFlat, pulse: pulse, reduceMotion: reduceMotion)
            if sparksOn {
                LineSparks(flat: shownFlat)
            }
        }
        .frame(height: 56)
        .frame(maxWidth: .infinity)
        .opacity(hidden ? 0 : (reduceMotion && pulse ? 0.55 : 1))
        .offset(y: hidden ? -36 : 0)
        .allowsHitTesting(false)
        .modifier(MarkEnter(active: entering && !hidden))
        .animation(live ? nil : .timingCurve(0.16, 1, 0.28, 1, duration: 1.08), value: hidden)
        .animation(live ? nil : .spring(response: 0.48, dampingFraction: 0.72), value: shownFlat)
        .animation(.easeInOut(duration: 0.28), value: pulse)
    }

    @ViewBuilder
    private func stage(flat: CGFloat, pulse: Bool, reduceMotion: Bool) -> some View {
        if reduceMotion {
            InlyAppLogo()
                .frame(width: 56, height: 56)
                .opacity(pulse ? 0.7 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                let width = 56 + flat * (geo.size.width - 88)
                // At rest the header shows the app-icon logo. The live strokes take over
                // as the pull flattens the mark (and for the refresh pulse).
                let rest: Double = pulse ? 0 : Double(max(0, 1 - flat * 6))
                ZStack {
                    pulsingStrokes(flat: flat, pulse: pulse, width: min(max(width, 56), geo.size.width * 0.86))
                        .opacity(1 - rest)
                    InlyAppLogo()
                        .frame(width: 56, height: 56)
                        .opacity(rest)
                }
                .frame(width: min(max(width, 56), geo.size.width * 0.86), height: 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 56)
        }
    }

    private func pulsingStrokes(flat: CGFloat, pulse: Bool, width: CGFloat) -> some View {
        TimelineView(.animation(paused: !pulse)) { timeline in
            let beat: CGFloat = pulse ? pulseBeat(timeline.date) : 1
            let mid = (pulse ? 2.55 : 2.25) * (0.86 + 0.14 * beat)
            let glow = (pulse ? 1.2 : 1) * (0.82 + 0.18 * beat)
            // The two strokes rotate onto the horizontal. The diagonal fades out as they
            // meet, so the refresh state is one line, not a doubled bar.
            ZStack {
                stroke(turn: 90 * (1 - flat), length: 56 * InlyNeonMark.verticalLength, mid: mid, glow: glow)
                stroke(
                    turn: InlyAppLogo.diagonalDegrees * (1 - flat),
                    length: 56 * InlyNeonMark.diagonalLength,
                    mid: mid,
                    glow: glow
                )
                .opacity(max(0, 1 - flat * 1.12))
            }
        }
        .frame(width: width, height: 56)
    }

    private func stroke(turn: CGFloat, length: CGFloat, mid: CGFloat, glow: CGFloat) -> some View {
        let grown = length + flat * 200
        return NeonTaperBar(length: grown, midWidth: mid, glow: glow)
            .rotationEffect(.degrees(turn))
    }

    private func pulseBeat(_ date: Date) -> CGFloat {
        let t = date.timeIntervalSinceReferenceDate
        return CGFloat(0.5 + 0.5 * sin(t * 2 * Double.pi / 0.72))
    }
}

/// Small red sparks that lift off the flattened line while the feed refreshes.
/// Driven by time, so they loop for as long as the pulse is on and vanish the instant it stops.
private struct LineSparks: View {
    var flat: CGFloat

    // Lift and fall a short way from the line so they stay in view (the header is only 56pt tall).
    private let sparks: [(x: CGFloat, vy: CGFloat, vx: CGFloat, wait: Double, dur: Double, size: CGFloat)] = [
        (-0.42, -14,  3, 0.00, 0.95, 3.6),
        (-0.28,  12, -2, 0.16, 1.05, 3.2),
        (-0.14, -16,  4, 0.08, 0.85, 3.8),
        ( 0.00, -18,  0, 0.24, 1.10, 4.2),
        ( 0.12,  14, -3, 0.04, 0.90, 3.4),
        ( 0.26, -15,  5, 0.20, 1.00, 3.6),
        ( 0.40,  11, -4, 0.12, 0.88, 3.3),
        (-0.34, -10,  2, 0.28, 0.80, 3.1),
        ( 0.18, -17,  2, 0.36, 1.00, 3.8),
        ( 0.32,  13, -5, 0.10, 0.92, 3.2),
        (-0.08, -13,  1, 0.32, 1.08, 4.0),
        ( 0.08,  10, -2, 0.44, 0.78, 3.0),
        (-0.22, -12,  3, 0.52, 0.96, 3.5),
        ( 0.36, -14, -3, 0.60, 0.86, 3.4),
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let line = min(size.width * 0.86, 56 + flat * (size.width - 88))
                let midY = size.height / 2
                let midX = size.width / 2
                for s in sparks {
                    var u = (t - s.wait) / s.dur
                    u -= floor(u)
                    if u < 0 { continue }
                    let fade = u < 0.15 ? u / 0.15 : max(0, 1 - (u - 0.15) / 0.85)
                    guard fade > 0.02 else { continue }
                    let x = midX + s.x * line + CGFloat(u) * s.vx * 4
                    let y = midY + CGFloat(u) * s.vy
                    let r = s.size * (1 - 0.35 * CGFloat(u))
                    ctx.drawLayer { layer in
                        layer.opacity = 0.85 * fade
                        layer.addFilter(.blur(radius: 3.2))
                        layer.fill(
                            Path(ellipseIn: CGRect(x: x - r * 2.2, y: y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                            with: .color(InlyPalette.caret)
                        )
                    }
                    ctx.drawLayer { layer in
                        layer.opacity = fade
                        layer.fill(
                            Path(ellipseIn: CGRect(x: x - r * 0.55, y: y - r * 0.55, width: r * 1.1, height: r * 1.1)),
                            with: .color(InlyPalette.hot)
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct MarkEnter: ViewModifier {
    var active: Bool
    @State private var played = false

    func body(content: Content) -> some View {
        content
            .opacity(active && !played ? 0 : 1)
            .offset(y: active && !played ? -24 : 0)
            .blur(radius: active && !played ? 6 : 0)
            .onAppear { run() }
            .onChange(of: active) { _, on in
                if on { played = false; run() }
            }
    }

    private func run() {
        guard active else { return }
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.16, 1, 0.28, 1, duration: 0.59)) {
                played = true
            }
        }
    }
}

/// One tapered neon bar. Used by the home header; rotation and length stay with the caller.
struct NeonTaperBar: View {
    var length: CGFloat
    var midWidth: CGFloat
    var glow: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            let a = CGPoint(x: 0, y: y)
            let b = CGPoint(x: size.width, y: y)
            InlyNeonMark.stroke(&ctx, from: a, to: b, midWidth: midWidth, glow: glow)
        }
        .frame(width: length, height: max(28, midWidth * 16))
        .accessibilityHidden(true)
    }
}
