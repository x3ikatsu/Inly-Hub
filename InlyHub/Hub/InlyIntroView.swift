// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import os
import SwiftUI

enum InlyMotto {
    static let text = "aut viam inveniam aut faciam"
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
            InlyIntroMark()
                .frame(width: 56, height: 56)
            Text(InlyMotto.text)
                .font(.system(size: 11, weight: .medium))
                .tracking(1.76)
                .foregroundStyle(Color.white.opacity(0.9))
                .shadow(color: Color.white.opacity(0.18), radius: 3)
                .multilineTextAlignment(.center)
                .offset(y: 44)
        }
        .opacity(opacity)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        // Plays on every launch; a tap skips it.
        .onTapGesture { skip() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Inly. \(InlyMotto.text)")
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
                .colorMultiply(Color(red: 1.0, green: 0.62, blue: 0.42))
                .opacity(0.9)
            InlyAppLogo()
        }
        .compositingGroup()
        .shadow(color: Color(red: 0.86, green: 0.22, blue: 0.10).opacity(0.55), radius: 10)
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
