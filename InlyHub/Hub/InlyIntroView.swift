// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import os
import SwiftUI

enum InlyMotto {
    static let text = "aut viam inveniam aut faciam"
    /// Launch-screen credit, bottom centre above the home indicator (public app, Ry t930u).
    static let credit = "Inly, Inc. by Ry"
}

/// The opening intro, matched to Ry's reference: the app-icon logo glowing on black, the motto
/// in small lowercase white type beneath it, held still. On screen for exactly 6.0 s
/// (`InlyIntroTiming`), then `onFinish`. Reduce Motion: no fade, a clean cut at 6.0 s.
struct InlyIntroScreen: View {
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opacity: Double = 1
    @State private var started = false
    @State private var finished = false

    private static let log = Logger(subsystem: "com.inly.hub", category: "intro")

    var body: some View {
        ZStack {
            Color.black
            #if !INLY_ADMIN
            InlyIntroOrbs()
                .frame(width: 168, height: 168)
                .accessibilityHidden(true)
            #endif
            InlyIntroMark()
                .frame(width: 56, height: 56)
            Text(InlyMotto.text)
                .font(.inlyText(11, weight: .medium, admin: .system(size: 11, weight: .medium)))
                .tracking(1.76)
                #if INLY_ADMIN
                .foregroundStyle(Color.white.opacity(0.9))
                #else
                // Ry t929u: the same grey as the founder line on the Inly SI profile (one token, HubTheme.founderGrey).
                .foregroundStyle(HubTheme.founderGrey)
                #endif
                .shadow(color: Color.white.opacity(0.18), radius: 3)
                .multilineTextAlignment(.center)
                .offset(y: 44)
        }
        .opacity(opacity)
        .ignoresSafeArea()
        #if !INLY_ADMIN
        // Ry t930u: "Inly, Inc. by Ry" centred just above the home indicator. The overlay sits outside
        // .ignoresSafeArea(), so it respects the bottom safe area. Colour is the profile description grey
        // (HubTheme.descriptionGrey); type matches the motto; it fades with the same `opacity` as the screen.
        .overlay(alignment: .bottom) {
            Text(InlyMotto.credit)
                .font(.inlyText(11, weight: .medium, admin: .system(size: 11, weight: .medium)))
                .tracking(1.76)
                .foregroundStyle(HubTheme.descriptionGrey)
                .multilineTextAlignment(.center)
                .padding(.bottom, 8)
                .opacity(opacity)
                .accessibilityIdentifier("inly.intro.credit")
        }
        #endif
        .contentShape(Rectangle())
        // Plays on every launch; a tap skips it.
        .onTapGesture { skip() }
        .accessibilityElement(children: .ignore)
        #if INLY_ADMIN
        .accessibilityLabel("Inly. \(InlyMotto.text)")
        #else
        .accessibilityLabel("Inly. \(InlyMotto.text). \(InlyMotto.credit)")
        #endif
        .accessibilityHint("Double-tap to skip")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { skip() }
        .task { await run() }
    }

    private func skip() {
        guard !finished else { return }
        finished = true
        Self.log.notice("intro skipped")
        if reduceMotion {
            opacity = 0
            onFinish()
        } else {
            withAnimation(.easeOut(duration: 0.22)) { opacity = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { onFinish() }
        }
    }

    private func run() async {
        guard !started else { return }
        started = true
        let shown = await InlyIntroTiming.run(
            clock: ContinuousClock(),
            reduceMotion: reduceMotion,
            fade: { withAnimation(.linear(duration: InlyIntroTiming.fadeSeconds)) { opacity = 0 } },
            finish: {
                guard !finished else { return }
                finished = true
                if reduceMotion { opacity = 0 }
                onFinish()
            }
        )
        if let shown {
            Self.log.notice("intro on screen \(InlyIntroTiming.seconds(shown), format: .fixed(precision: 4), privacy: .public) s")
        }
    }
}

/// The app-icon logo with the warm bloom from the intro reference: a wide soft glow, a tight
/// ember glow, then the crisp icon strokes. Static, so it's the same with Reduce Motion.
struct InlyIntroMark: View {
    var body: some View {
        ZStack {
            InlyAppLogo()
                .blur(radius: 9)
                .opacity(0.85)
                .scaleEffect(1.04)
            InlyAppLogo()
                .blur(radius: 2.2)
                #if INLY_ADMIN
                .colorMultiply(Color(red: 1.0, green: 0.62, blue: 0.42))
                #else
                .colorMultiply(InlyCrimson.brand)   // glow #690008 (t810u)
                #endif
                .opacity(0.9)
            InlyAppLogo()
        }
        .compositingGroup()
        #if INLY_ADMIN
        .shadow(color: Color(red: 0.86, green: 0.22, blue: 0.10).opacity(0.55), radius: 10)
        #else
        .shadow(color: InlyCrimson.brand.opacity(0.55), radius: 10)
        #endif
        .accessibilityHidden(true)
    }
}

/// One shared center line for the top of the home feed: the logo and, in Inly Admin, the
/// SI · Admin chip are both centered on it (measured from the top safe-area edge).
enum InlyHeaderLayout {
    static let markHeight: CGFloat = 56
    static let centerLine: CGFloat = 16
    /// Top padding for a `markHeight`-tall row so its center sits on `centerLine`.
    static var rowTop: CGFloat { centerLine - markHeight / 2 }
}
