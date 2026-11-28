// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// 271074 calm houses (Ry 3:46 AM, Nov 26 2026): LUV and H3r screens, feeling first. Public InlyHub only; Admin keeps
// its views (every call site is #if INLY_ADMIN original / #else calm). Each house's own shipped mark is the anchor
// (LuvMark, HerMark), tinted #690008 with a soft glow. VoiceOver keeps the full sentences.

#if !INLY_ADMIN
import SwiftUI

/// The shipped house mark (template image) in #690008, stacked for presence, with a soft radial light. No square clip.
struct CalmHouseMark: View {
    enum Kind { case luv, her }
    var kind: Kind
    var size: CGFloat
    var glow: CGFloat = 0.7

    private var image: some View {
        Image(kind == .luv ? "LuvMark" : "HerMark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(InlyCrimson.brand)
    }

    var body: some View {
        let w = kind == .luv ? size * 2.1 : size * 1.3
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.5 * glow), InlyCrimson.brand.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: w * 0.8))
                .frame(width: w * 1.9, height: w * 1.9)
                .allowsHitTesting(false)
            image.frame(width: w, height: size).blur(radius: size * 0.12).opacity(glow)
            image.frame(width: w, height: size).opacity(0.45 + 0.55 * glow)
            image.frame(width: w, height: size).opacity(glow)
        }
        .frame(width: w, height: size)
        .accessibilityHidden(true)
    }
}

/// A LUV room glyph drawn unlit: dotted #690008 outline with one ember where it will light. Bigger than LuvGlyph.
struct CalmLuvRoomGlyph: View {
    var kind: LuvPick
    var size: CGFloat = 86
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { t in
            let pulse = reduceMotion ? 0.7 : 0.55 + 0.45 * (0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 2 * .pi / 4))
            Canvas { ctx, sz in
                let s = sz.width / 22
                let dash = StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [1.5, 4])
                var ember = CGPoint(x: sz.width / 2, y: sz.height / 2)
                switch kind {
                case .a:
                    let r = sz.width * 0.36
                    ctx.stroke(Path(ellipseIn: CGRect(x: sz.width / 2 - r, y: sz.height / 2 - r, width: r * 2, height: r * 2)),
                               with: .color(InlyCrimson.brand), style: dash)
                case .b:
                    var p = Path()
                    p.move(to: CGPoint(x: 3 * s, y: 8.5 * s)); p.addLine(to: CGPoint(x: 19 * s, y: 8.5 * s))
                    p.move(to: CGPoint(x: 3 * s, y: 13.5 * s)); p.addLine(to: CGPoint(x: 19 * s, y: 13.5 * s))
                    ctx.stroke(p, with: .color(InlyCrimson.brand), style: dash)
                    ember = CGPoint(x: 3 * s, y: 8.5 * s)
                case .c:
                    var p = Path()
                    p.move(to: CGPoint(x: 11 * s, y: 2.5 * s)); p.addLine(to: CGPoint(x: 19.5 * s, y: 11 * s))
                    p.addLine(to: CGPoint(x: 11 * s, y: 19.5 * s)); p.addLine(to: CGPoint(x: 2.5 * s, y: 11 * s)); p.closeSubpath()
                    ctx.stroke(p, with: .color(InlyCrimson.brand), style: dash)
                }
                let er: CGFloat = 3.2
                ctx.fill(Path(ellipseIn: CGRect(x: ember.x - er * 3, y: ember.y - er * 3, width: er * 6, height: er * 6)),
                         with: .radialGradient(Gradient(colors: [InlyCrimson.brand.opacity(0.6 * pulse), .clear]),
                                               center: ember, startRadius: 0, endRadius: er * 3))
                ctx.fill(Path(ellipseIn: CGRect(x: ember.x - er, y: ember.y - er, width: er * 2, height: er * 2)),
                         with: .color(InlyCrimson.brand.opacity(0.5 + 0.5 * pulse)))
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}

/// A LUV room before anything is out: the LUV mark, the unlit glyph, the room name. VoiceOver reads the sentence.
struct CalmLuvRoom: View {
    var kind: LuvPick
    var sentence: String

    var body: some View {
        VStack(spacing: 46) {
            CalmHouseMark(kind: .luv, size: 34, glow: 0.75)
                .padding(.top, 60)
            CalmLuvRoomGlyph(kind: kind)
            Text(TabHoldMenuOverlay.luvName(kind))
                .font(.inly(11, weight: .semibold))
                .tracking(1.8)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.fg.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sentence)
        .onAppear { CalmHaptics.orb(0) }
    }
}

/// RR before there's content: the H3r mark, then the RR twin mark lit.
struct CalmRRPage: View {
    var body: some View {
        VStack(spacing: 70) {
            CalmHouseMark(kind: .her, size: 56, glow: 0.7)
                .padding(.top, 110)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 110))
                    .frame(width: 240, height: 240)
                TwinMark(letter: "R", heavy: true)
                    .foregroundStyle(InlyCrimson.brand)
                    .scaleEffect(2.2)
                    .shadow(color: InlyCrimson.brand, radius: 10)
            }
            .frame(height: 80)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RR is the other wing.")
        .onAppear { CalmHaptics.orb(0) }
    }
}

/// H3r › After hours (Work Focus): the H3r mark resting dim, a moon, two words, and a quiet Talk pill.
struct CalmAfterHours: View {
    var onTalk: () -> Void

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            CalmHouseMark(kind: .her, size: 70, glow: 0.38)
            VStack(spacing: 10) {
                Image(systemName: "moon")
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(HubTheme.fg.opacity(0.6))
                Text(WorkFocusCopy.afterHoursTitle)
                    .font(.inly(11, weight: .semibold))
                    .tracking(1.8)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.fg.opacity(0.5))
            }
            .padding(.top, 30)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(WorkFocusCopy.afterHoursTitle). \(WorkFocusCopy.afterHoursBody) \(WorkFocusCopy.afterHoursDetail)")
            Button {
                HubHaptics.press()
                onTalk()
            } label: {
                HStack(spacing: 10) {
                    InlyAppLogo().frame(width: 20, height: 20)
                    Image(systemName: "bubble.left")
                        .font(.system(size: 15))
                        .foregroundStyle(HubTheme.fg)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 11)
                .overlay(Capsule().stroke(InlyCrimson.brand, lineWidth: 1.3))
                .shadow(color: InlyCrimson.brand.opacity(0.6), radius: 10)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WorkFocusCopy.talk)
            .accessibilityIdentifier("work-focus-talk")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HubTheme.bg.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("work-focus-after-hours")
        .onAppear { CalmHaptics.orb(0) }
    }
}

/// Onboarding stage, LUV card: the LUV mark and the three rooms as glowing glyphs.
struct CalmLuvCoachStage: View {
    var body: some View {
        VStack(spacing: 34) {
            CalmHouseMark(kind: .luv, size: 40, glow: 0.8)
            HStack(spacing: 22) {
                ForEach(LuvPick.allCases) { p in
                    ZStack {
                        Circle().fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 28))
                        Circle().stroke(InlyCrimson.brand.opacity(0.6), lineWidth: 1)
                        LuvGlyph(kind: p, heavy: true).foregroundStyle(HubTheme.fg)
                    }
                    .frame(width: 50, height: 50)
                }
            }
        }
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hold the LUV tab to choose a room: Collections, Lookbook or Drops.")
    }
}

/// Onboarding stage, H3r card: the H3r mark and the two wings growing as a small menu.
struct CalmHerCoachStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        VStack(spacing: 28) {
            CalmHouseMark(kind: .her, size: 40, glow: 0.8)
            VStack(spacing: 0) {
                row("B", lit: true)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                row("R", lit: false)
            }
            .frame(width: 150)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(InlyCrimson.brand.opacity(0.7), lineWidth: 0.8))
            .scaleEffect(grown || reduceMotion ? 1 : 0.4, anchor: .bottomTrailing)
            .opacity(grown || reduceMotion ? 1 : 0)
        }
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.4)) { grown = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hold the H3r tab to choose Bloodbook or RR. Bloodbook fills the screen: stay, or go deeper. RR is the other wing.")
    }

    private func row(_ letter: Character, lit: Bool) -> some View {
        HStack {
            TwinMark(letter: letter).foregroundStyle(lit ? InlyCrimson.brand : HubTheme.fg).scaleEffect(0.8)
            Spacer()
            if lit { Circle().fill(InlyCrimson.brand).frame(width: 6, height: 6).shadow(color: InlyCrimson.brand, radius: 4) }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(lit ? InlyCrimson.brand.opacity(0.22) : .clear)
    }
}
#endif
