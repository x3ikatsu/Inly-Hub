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
                if stage == .name {
                    nameBlock
                } else {
                    QuietReveal(text: line)
                        .padding(.top, 32)
                        .padding(.horizontal, 32)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if stage == .houses || stage == .si {
                    primaryButton(InlyOnboardingCopy.continueTitle, action: onContinue)
                        .padding(.top, 28)
                        .padding(.horizontal, 28)
                }
                Spacer(minLength: 28)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: stage)
        .accessibilityIdentifier(identifier)
    }

    private var line: String {
        switch stage {
        case .houses: return InlyOnboardingCopy.houses
        case .si: return InlyOnboardingCopy.si
        case .name: return InlyOnboardingCopy.askName
        case .stop: return InlyOnboardingCopy.stop
        }
    }

    private var stayLine: String? {
        InlyOnboardingPrivacy.stayLine(
            backupEnabled: InlyOnboardingFacts.backupEnabled(),
            encryptedCopyExists: InlyOnboardingFacts.encryptedCopyExists()
        )
    }

    private var nameBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuietReveal(text: InlyOnboardingCopy.askName)
            nameField
                .padding(.top, 16)
            if let stayLine {
                Text(stayLine)
                    .font(.inly(17))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .accessibilityLabel(stayLine)
            }
            primaryButton(InlyOnboardingCopy.pass, action: onPass)
                .padding(.top, 28)
            underButton
                .padding(.top, 12)
        }
        .padding(.top, 32)
        .padding(.horizontal, 28)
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
            if stayLine != nil {
                InlyOnboardingChatsStay()
            } else {
                Color.clear.frame(height: 8)
            }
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
        TextField(InlyOnboardingCopy.namePlaceholder, text: $name)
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
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(InlyOnboardingCopy.under)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            HubHaptics.enter()
            action()
        } label: {
            Text(title)
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color.white, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Orbs around the official logo, plus a few field specks. Drawn, not imaged.
struct InlyIntroOrbs: View {
    var frozen: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var still: Bool { frozen || reduceMotion }

    var body: some View {
        // No frame cap: the display's own rate (120 Hz on ProMotion). The old 1/30 s floor made the orbs step at 30 fps.
        TimelineView(.animation(minimumInterval: still ? 60 : nil, paused: still)) { timeline in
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
        dock
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("LUV on the left, Home in the middle, H3r on the right")
    }

    private var dock: some View {
        // Only the pulse and the ring tick per frame. The glass capsule sits outside the timeline, so the
        // Liquid Glass layer is built once instead of being rebuilt on every tick. No frame cap (120 Hz on ProMotion).
        TimelineView(.animation(minimumInterval: reduceMotion ? 60 : nil, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let focus = InlyOnboardingCue.tab(for: beat)
            HStack(spacing: 0) {
                tab(.luv, focus: focus, time: time)
                tab(.home, focus: focus, time: time)
                tab(.her, focus: focus, time: time)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(maxWidth: HubTheme.dockMaxWidth)
        .hubGlass(.dock, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityHidden(true)
    }

    private func tab(_ id: HubTab, focus: HubTab, time: TimeInterval) -> some View {
        let on = id == focus
        let scale = pulse(on: on, time: time)
        let ring = holdRing(on: on, time: time)
        return ZStack {
            if on {
                Capsule().fill(Inly.Color.surface(admin: Color.white.opacity(0.12))).frame(width: 64, height: 40)
                    .overlay { Capsule().strokeBorder(Inly.Color.allBlack ? Inly.Color.bubbleHairline : .clear, lineWidth: Inly.Color.hairlineWidth) }
            }
            if ring > 0 {
                Circle()
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
                    .background(
                        Circle().stroke(InlyCrimson.brand.opacity(0.7), lineWidth: 1.2).blur(radius: 3)
                    )
                    .frame(width: ring, height: ring)
            }
            VStack(spacing: 6) {
                icon(id, heavy: true)
                    .scaleEffect(scale)
                Text(label(id))
                    .font(.inly(13, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 72)
    }

    private func label(_ id: HubTab) -> String {
        switch id {
        case .luv: "LUV"
        case .home: "Home"
        case .her: "H3r"
        }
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
        VStack(spacing: 22) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Basic")
                        .font(.inly(17, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text("Set replies")
                        .font(.inly(15))
                        .foregroundStyle(Color.white.opacity(0.86))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .hubGlass(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Spacer(minLength: 8)
                VStack(spacing: 4) {
                    InlyAppLogo()
                        .frame(width: 28, height: 28)
                    Text("Home")
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
            }
            swipeCue
                .frame(height: 36)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Swipe left to Basic. Set replies.")
    }

    private var swipeCue: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 60 : nil, paused: reduceMotion)) { timeline in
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

/// A phone with the word Chats inside it. No arrow leaves the phone.
private struct InlyOnboardingChatsStay: View {
    var body: some View {
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                .frame(width: 120, height: 200)
                .overlay {
                    Text("Chats")
                        .font(.inly(17, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
            Text("On this iPhone")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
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
