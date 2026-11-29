// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public first launch only. Orbs, the field, the dock, and the swipe cue are drawn here.
// No video, no new images. The logo and the house marks are the official assets.

#if !INLY_ADMIN
import SwiftUI

enum InlyOnboardingStage: Int {
    case houses, si, name, stop
}

/// Which dock icon the cue is on. `inlyIntroBeat` still selects it so a clip can hold one frame.
enum InlyOnboardingCue {
    static func tab(for beat: String) -> HubTab {
        switch beat {
        case "luv": return .luv
        case "her", "split", "bb", "herHold", "rr": return .her
        default: return .home
        }
    }

    static func holding(_ beat: String) -> Bool {
        switch beat {
        case "menu", "homeHold", "herHold", "split": return true
        default: return false
        }
    }
}

struct InlyOnboardingFlow: View {
    var stage: InlyOnboardingStage
    var beat: String
    @Binding var name: String
    var onContinue: () -> Void
    var onPass: () -> Void
    var onUnderage: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                picture
                    .frame(maxWidth: 340)
                    .padding(.horizontal, 28)
                QuietReveal(text: line)
                    .padding(.top, 32)
                    .padding(.horizontal, 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if stage == .name {
                    nameField
                        .padding(.top, 22)
                        .padding(.horizontal, 32)
                    underButton
                        .padding(.top, 18)
                }
                Spacer(minLength: 96)
            }
            if stage == .houses || stage == .si {
                corner(InlyOnboardingCopy.continueTitle, action: onContinue)
            } else if stage == .name {
                corner(InlyOnboardingCopy.pass, action: onPass)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: stage)
        .accessibilityIdentifier(identifier)
    }

    private var line: String {
        switch stage {
        case .houses: return InlyOnboardingCopy.houses
        case .si: return InlyOnboardingCopy.si
        case .name:
            return InlyOnboardingPrivacy.nameLine(
                backupEnabled: InlyOnboardingFacts.backupEnabled(),
                encryptedCopyExists: InlyOnboardingFacts.encryptedCopyExists()
            )
        case .stop: return InlyOnboardingCopy.stop
        }
    }

    private var identifier: String {
        switch stage {
        case .houses: return "inly.onboarding.houses"
        case .si: return "inly.onboarding.si"
        case .name: return "inly.onboarding.name"
        case .stop: return "inly.onboarding.stop"
        }
    }

    @ViewBuilder
    private var picture: some View {
        switch stage {
        case .houses:
            InlyOnboardingHome(beat: beat)
        case .si:
            InlyOnboardingSwipe()
        case .name:
            InlyOnboardingNameMark(name: name)
        case .stop:
            ZStack {
                InlyIntroOrbs(frozen: true)
                InlyAppLogo()
                    .frame(width: 56, height: 56)
            }
            .frame(width: 140, height: 140)
            .accessibilityHidden(true)
        }
    }

    private var nameField: some View {
        TextField("Name (optional)", text: $name)
            .textInputAutocapitalization(.words)
            .font(.inly(17))
            .foregroundStyle(Color.white.opacity(0.92))
            .tint(Color.white)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1)
            }
            .accessibilityLabel("Name")
            .onChange(of: name) { _, _ in HubHaptics.key() }
    }

    private var underButton: some View {
        Button {
            HubHaptics.key()
            onUnderage()
        } label: {
            Text(InlyOnboardingCopy.under)
                .font(.inly(13))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(InlyOnboardingCopy.under)
    }

    private func corner(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            HubHaptics.enter()
            action()
        } label: {
            Text(title)
                .font(.inly(15))
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.vertical, 14)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 28)
        .padding(.bottom, 36)
    }
}

/// Orbs around the official logo, plus a few field specks. Drawn, not imaged.
struct InlyIntroOrbs: View {
    var frozen: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var still: Bool { frozen || reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: still ? 60 : 1.0 / 30.0, paused: still)) { timeline in
            let turn = still ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.28
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let span = min(size.width, size.height)
                for i in 0..<14 {
                    let a = Double(i) / 14.0 * .pi * 2 + turn * 0.35
                    let r = span * (0.34 + 0.08 * Double(i % 3))
                    let p = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r * 0.92)
                    let d: CGFloat = i % 4 == 0 ? 2.2 : 1.4
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2)),
                        with: .color(Color.white.opacity(0.10 + Double(i % 3) * 0.04))
                    )
                }
                let radii: [CGFloat] = [0.62, 0.78, 0.70, 0.86, 0.66, 0.80]
                for i in radii.indices {
                    let base = Double(i) / Double(radii.count) * .pi * 2 - .pi / 2
                    let a = base + turn * (i % 2 == 0 ? 1 : -0.72)
                    let r = span * radii[i] * 0.46
                    let p = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
                    let d: CGFloat = i == 0 ? 7 : (i % 2 == 0 ? 4.5 : 3.2)
                    if i == 0 {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: p.x - d * 2.2, y: p.y - d * 2.2, width: d * 4.4, height: d * 4.4)),
                            with: .color(InlyCrimson.brand.opacity(0.55))
                        )
                    }
                    let fill: Color = i == 0 ? InlyCrimson.brand : Color.white.opacity(i == 3 ? 0.72 : 0.40)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)),
                        with: .color(fill)
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The real dock, at native size: official LUV and H3r marks, the Home symbol, glass capsule.
/// A pulse, then a ring, is the hold.
private struct InlyOnboardingHome: View {
    var beat: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 28) {
            HStack(spacing: 48) {
                LuvMark(heavy: true)
                    .foregroundStyle(Color.white.opacity(0.92))
                HerMark(heavy: true)
                    .foregroundStyle(Color.white.opacity(0.92))
            }
            .accessibilityHidden(true)
            dock
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("LUV, Home, and H3r")
    }

    private var dock: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 60 : 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let focus = InlyOnboardingCue.tab(for: beat)
            HStack(spacing: 0) {
                tab(.luv, focus: focus, time: time)
                tab(.home, focus: focus, time: time)
                tab(.her, focus: focus, time: time)
            }
            .padding(.horizontal, 8)
            .frame(height: HubTheme.dockHeight)
            .frame(maxWidth: HubTheme.dockMaxWidth)
            .hubGlass(.dock, in: Capsule())
        }
        .accessibilityHidden(true)
    }

    private func tab(_ id: HubTab, focus: HubTab, time: TimeInterval) -> some View {
        let on = id == focus
        let scale = pulse(on: on, time: time)
        let ring = holdRing(on: on, time: time)
        return ZStack {
            if on {
                Capsule().fill(Color.white.opacity(0.12)).frame(width: 64, height: 40)
            }
            if ring > 0 {
                Circle()
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
                    .background(
                        Circle().stroke(InlyCrimson.brand.opacity(0.7), lineWidth: 1.2).blur(radius: 3)
                    )
                    .frame(width: ring, height: ring)
            }
            icon(id, heavy: on)
                .scaleEffect(scale)
        }
        .frame(maxWidth: .infinity)
        .frame(height: HubTheme.dockHeight)
    }

    private func pulse(on: Bool, time: TimeInterval) -> CGFloat {
        guard on, !reduceMotion, !InlyOnboardingCue.holding(beat) else { return 1 }
        let wave = 0.5 + 0.5 * sin(time * 2 * .pi / 1.8)
        return 1 + 0.06 * wave
    }

    /// Contracts onto the icon, the way a hold feels. Still, if motion is reduced.
    private func holdRing(on: Bool, time: TimeInterval) -> CGFloat {
        guard on else { return 0 }
        if reduceMotion || InlyOnboardingCue.holding(beat) { return 36 }
        let phase = time.truncatingRemainder(dividingBy: 3.2)
        guard phase > 1.7 else { return 0 }
        let u = min(1, (phase - 1.7) / 0.7)
        return 54 - 18 * u
    }

    @ViewBuilder
    private func icon(_ id: HubTab, heavy: Bool) -> some View {
        switch id {
        case .luv:
            LuvMark(heavy: heavy).foregroundStyle(Color.white.opacity(heavy ? 1 : 0.55))
        case .home:
            HomeMark(heavy: heavy, size: 26).foregroundStyle(Color.white.opacity(heavy ? 1 : 0.55))
        case .her:
            HerMark(heavy: heavy).foregroundStyle(Color.white.opacity(heavy ? 1 : 0.55))
        }
    }
}

/// A slice of Inly SI: the logo, Basic, and a dot that drifts left.
private struct InlyOnboardingSwipe: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 28) {
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: 32, height: 32)
                    .hubGlass(.regular, in: Circle())
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    InlyAppLogo()
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Inly SI")
                            .font(.inly(15, weight: .semibold))
                            .foregroundStyle(Color.white)
                        Text("Basic")
                            .font(.inly(12))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .hubGlass(.regular, in: Capsule())
                Spacer(minLength: 8)
                Color.clear.frame(width: 32, height: 32)
            }
            swipeCue
                .frame(height: 28)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Swipe left")
    }

    private var swipeCue: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 60 : 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let p = progress(timeline.date.timeIntervalSinceReferenceDate)
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 2)
                ForEach(0..<4, id: \.self) { i in
                    let trail = p - CGFloat(i) * 0.06
                    Circle()
                        .fill(Color.white.opacity(0.85 - Double(i) * 0.18))
                        .frame(width: 12 - CGFloat(i) * 2, height: 12 - CGFloat(i) * 2)
                        .offset(x: x(trail))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func progress(_ time: TimeInterval) -> CGFloat {
        if reduceMotion { return 1 }
        let loop = time.truncatingRemainder(dividingBy: 2.6) / 2.6
        return CGFloat(loop)
    }

    private func x(_ p: CGFloat) -> CGFloat {
        let clamped = min(1, max(0, p))
        return 72 - clamped * 144
    }
}

/// Code-drawn profile mark. No photo asset.
private struct InlyOnboardingNameMark: View {
    var name: String

    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.06))
            Circle().stroke(Color.white.opacity(0.16), lineWidth: 1)
            if initials.isEmpty {
                person
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(width: 46, height: 46)
            } else {
                Text(initials)
                    .font(.inly(28, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
            }
        }
        .frame(width: 96, height: 96)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var initials: String {
        IntroMemory.initials(from: name)
    }

    private var person: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 80
            var head = Path()
            head.addEllipse(in: CGRect(x: (40 - 14) * s, y: (30 - 14) * s, width: 28 * s, height: 28 * s))
            ctx.fill(head, with: .foreground)
            var body = Path()
            body.move(to: CGPoint(x: 14 * s, y: 74 * s))
            body.addCurve(
                to: CGPoint(x: 40 * s, y: 48 * s),
                control1: CGPoint(x: 18 * s, y: 58 * s),
                control2: CGPoint(x: 27 * s, y: 48 * s)
            )
            body.addCurve(
                to: CGPoint(x: 66 * s, y: 74 * s),
                control1: CGPoint(x: 53 * s, y: 48 * s),
                control2: CGPoint(x: 62 * s, y: 58 * s)
            )
            ctx.fill(body, with: .foreground)
        }
    }
}

private struct QuietReveal: View {
    var text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        Text(text)
            .font(.inly(17))
            .foregroundStyle(Color.white.opacity(0.86))
            .fixedSize(horizontal: false, vertical: true)
            .opacity(reduceMotion || shown ? 1 : 0)
            .onAppear { reveal() }
            .onChange(of: text) { _, _ in reveal() }
            .accessibilityLabel(text)
    }

    private func reveal() {
        if reduceMotion {
            shown = true
            return
        }
        shown = false
        withAnimation(.easeOut(duration: 1.15)) { shown = true }
    }
}
#endif
