import SwiftUI

/// Feed header mark, ported from `src/components/hub/home-mark.tsx`.
/// At rest: the crossed Inly logo at the top of Home.
/// On pull: the two thin strokes flatten into one horizontal line (`flat` 0...1).
/// While refreshing (`pulse`): that line breathes slowly (1.6 s). No sparks, no glow.
/// When the refresh ends, the line springs back into the cross and the pulse stops.
/// Reduce Motion: the crossed logo stays put; a simple fade marks the refresh. No sparks.
struct HomeMarkView: View {
    var flat: CGFloat = 0
    /// GB-49: 0 = at its normal size and place at the top; 1 = grown and lowered into the pull gap (public app).
    var lift: CGFloat = 0
    var live: Bool = false
    var pulse: Bool = false
    var hidden: Bool = false
    var entering: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // refresh-weight (Ry t880u/t881u, 19 Nov 2026: "slower, beautiful, get rid of that sparkly shit, high rez",
    // "it needs weight"). Clean vector strokes in #690008 only: no glow layers, no blur, no sparks, no rasters while
    // it moves. The mark is heavy:
    //  - Following the finger: a critically damped spring (mass 2.4, stiffness 120, damping 34, zeta 1.00), so the
    //    strokes lag a little behind the pull and never bounce. The pull itself is eased in (smoothstep), so it
    //    starts slowly and gathers.
    //  - Letting go / settling: mass 3.0, stiffness 70, damping 27 (zeta 0.93): one tiny overshoot (<1%), lands in
    //    about 0.9 s, then HomePull plays a light tap.
    //  - Refreshing: the flat line breathes, 1.6 s per cycle, ease-in-out (a cosine), 62-100% of its length.
    static let follow = Animation.interpolatingSpring(mass: 2.4, stiffness: 120, damping: 34)
    static let settle = Animation.interpolatingSpring(mass: 3.0, stiffness: 70, damping: 27)
    static let breath: Double = 1.6
    static var red: Color { InlyMiniTabBar.red }

    var body: some View {
        #if INLY_ADMIN
        let raw: CGFloat = reduceMotion ? 0 : min(max(flat, 0), 1)
        let shownFlat = raw * raw * (3 - 2 * raw)
        stage(flat: shownFlat)
            .frame(height: 56)
            .frame(maxWidth: .infinity)
            .opacity(hidden ? 0 : (reduceMotion && pulse ? 0.55 : 1))
            .offset(y: hidden ? -36 : 0)
            .allowsHitTesting(false)
            .modifier(MarkEnter(active: entering && !hidden))
            .animation(live ? nil : .timingCurve(0.16, 1, 0.28, 1, duration: 1.08), value: hidden)
            .animation(reduceMotion ? nil : (live ? Self.follow : Self.settle), value: shownFlat)
            .animation(.easeInOut(duration: 0.6), value: pulse)
        #else
        // GB-49: the morph tracks the finger 1:1 while it is down (no animation), and springs (response 0.5,
        // damping 0.6) on release, when the refresh ends, and when the logo returns to the top.
        let e: CGFloat = reduceMotion ? 0 : min(max(flat, 0), 1)
        let l: CGFloat = reduceMotion ? 0 : min(max(lift, 0), 1)
        heavyStage(e: e, lift: l)
            .frame(height: 56)
            .frame(maxWidth: .infinity)
            .opacity(hidden ? 0 : (reduceMotion && pulse ? 0.55 : 1))
            .offset(y: hidden ? -36 : 0)
            .allowsHitTesting(false)
            .modifier(MarkEnter(active: entering && !hidden))
            .animation(live ? nil : .timingCurve(0.16, 1, 0.28, 1, duration: 1.08), value: hidden)
            .animation(reduceMotion || live ? nil : InlyLogoTrace.spring, value: e)
            .animation(reduceMotion || live ? nil : InlyLogoTrace.spring, value: l)
        #endif
    }

    #if INLY_ADMIN
    @ViewBuilder
    private func stage(flat: CGFloat) -> some View {
        legacyStage(flat: flat)
    }
    #endif

    #if !INLY_ADMIN
    /// GB-49 (Ry, 26 Nov 2026), replacing 271059's "heavy mark": pulling morphs the official logo's two strokes into
    /// one thin line (InlyLogoMorph.swift, traced from the official asset) while the logo grows a little and drops
    /// into the pull gap; the line breathes while the feed refreshes; then it springs back into the cross and the logo
    /// springs back to its original size and its place at the top. At rest this is the official InlyLogo image.
    /// Reduce Motion: no morph, a quiet fade.
    @ViewBuilder
    private func heavyStage(e: CGFloat, lift: CGFloat) -> some View {
        if reduceMotion {
            #if INLY_ZOEY_CHAT
            let fade: CGFloat = pulse ? 0.7 : HomeMarkMotion.shared.breath
            #else
            let fade: CGFloat = pulse ? 0.7 : 1
            #endif
            InlyAppLogo()
                .frame(width: 56, height: 56)
                .opacity(fade)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            #if INLY_ZOEY_CHAT
            let voiceOn = HomeMarkMotion.shared.voiceGain > 0.001
            TimelineView(.animation(paused: !pulse && !voiceOn)) { timeline in
                InlyLogoMorphStage(
                    e: e,
                    lift: lift,
                    breath: pulse ? Self.breathe(timeline.date) : 1,
                    pulsing: pulse,
                    voiceMix: HomeMarkMotion.shared.voiceGain,
                    voiceBands: ZoeyVoiceLevel.shared.bands,
                    tabFaint: false,
                    displaySize: InlyLogoTrace.restSize
                )
            }
            .frame(height: 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #else
            TimelineView(.animation(paused: !pulse)) { timeline in
                InlyLogoMorphStage(e: e, lift: lift, breath: pulse ? Self.breathe(timeline.date) : 1, pulsing: pulse)
            }
            .frame(height: 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        }
    }
    #endif

    @ViewBuilder
    private func legacyStage(flat: CGFloat) -> some View {
        if reduceMotion {
            InlyAppLogo()
                .frame(width: 56, height: 56)
                .opacity(pulse ? 0.7 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                let maxW = geo.size.width * 0.62
                let width = 56 + flat * (maxW - 56)
                // At rest only the app logo shows; the vector strokes take over as the pull starts and are removed
                // (not just faded) once the mark is back at rest, so nothing lingers at the top of the feed.
                let strokes: Double = pulse ? 1 : Double(min(1, flat * 6))
                ZStack {
                    if strokes > 0.001 {
                        breathingStrokes(flat: flat, width: width)
                            .opacity(strokes)
                    }
                    InlyAppLogo()
                        .frame(width: 56, height: 56)
                        .opacity(1 - strokes)
                }
                .frame(width: width, height: 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 56)
        }
    }

    private func breathingStrokes(flat: CGFloat, width: CGFloat) -> some View {
        TimelineView(.animation(paused: !pulse)) { timeline in
            let b: CGFloat = pulse ? Self.breathe(timeline.date) : 1
            // Thickness answers the pull a little: 2.2 pt at rest to 3.0 pt flat.
            let weight = 2.2 + 0.8 * flat
            ZStack {
                VectorStroke(length: (56 + flat * (width - 56)) * (pulse ? 0.62 + 0.38 * b : 1), weight: weight)
                    .rotationEffect(.degrees(90 * (1 - flat)))
                VectorStroke(length: (56 * InlyNeonMark.diagonalLength) * (1 - flat) + flat * width, weight: weight)
                    .rotationEffect(.degrees(InlyAppLogo.diagonalDegrees * (1 - flat)))
                    .opacity(max(0, 1 - flat * 1.12))
            }
            .foregroundStyle(Self.red)
        }
        .frame(width: max(width, 80), height: 56)
    }

    /// 0...1...0 over one breath, eased in and out (cosine).
    static func breathe(_ date: Date) -> CGFloat {
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: breath) / breath
        return CGFloat(0.5 - 0.5 * cos(t * 2 * .pi))
    }
}

/// One straight stroke with round caps, centred: a vector path, crisp at any scale.
private struct VectorStroke: View {
    var length: CGFloat
    var weight: CGFloat
    var body: some View {
        Capsule(style: .continuous)
            .frame(width: max(length, weight), height: weight)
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


