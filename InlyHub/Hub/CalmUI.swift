// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// 271074 calm pass (Ry, 26 Nov 2026: "use feeling, text isn't the only language humans understand").
// Public InlyHub only. Inly Admin compiles this folder too, so everything here is behind !INLY_ADMIN and
// every call site keeps Admin's original view under #if INLY_ADMIN.
// Feeling first: the official InlyLogo asset, #690008 light, space, icons and soft haptics. Words stay for consent,
// the clinician lines and the crisis lines. Reduce Motion keeps light but drops movement.

#if !INLY_ADMIN
import CoreHaptics
import SwiftUI
import UIKit

// MARK: - Haptics

/// Small, soft taps for the calm screens. Always well below notification strength.
/// UIKit generators follow Settings › Sounds & Haptics › System Haptics.
enum CalmHaptics {
    /// A sheet opening: one slow swell (soft 0.3, then 0.5).
    static func swell() {
        let g = UIImpactFeedbackGenerator(style: .soft)
        g.prepare()
        g.impactOccurred(intensity: 0.3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { g.impactOccurred(intensity: 0.5) }
    }

    /// A mood orb: the tap grows with the orb (level 0...4).
    static func orb(_ level: Int) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.3 + 0.1 * CGFloat(max(0, min(4, level))))
    }

    /// "Not this week" and other quiet exits: one dull tap.
    static func dull() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.28)
    }

    /// A switch turning on: a little warmth.
    static func warm() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
    }
}

/// Core Haptics for the calm breath: a soft swell on the inhale, a faint pulse on the hold, a fade on the exhale.
/// Peak intensity 0.32 (a notification is 1.0). No sound. Silently does nothing on hardware without haptics.
@MainActor
final class CalmBreathHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    func start() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, engine == nil else { return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = true
            e.resetHandler = { [weak e] in try? e?.start() }
            try e.start()
            engine = e
        } catch {
            engine = nil
        }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        engine?.stop(completionHandler: nil)
        engine = nil
    }

    func play(_ phase: CalmBreathPhase, duration: TimeInterval) {
        guard let engine else { return }
        let d = max(1, duration)
        var events: [CHHapticEvent] = []
        var curves: [CHHapticParameterCurve] = []
        func p(_ id: CHHapticEvent.ParameterID, _ v: Float) -> CHHapticEventParameter { .init(parameterID: id, value: v) }
        switch phase {
        case .inhale:
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [p(.hapticIntensity, 1), p(.hapticSharpness, 0.08)],
                                        relativeTime: 0, duration: d * 0.95))
            curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 0.04), .init(relativeTime: d * 0.7, value: 0.32), .init(relativeTime: d * 0.95, value: 0.18),
            ], relativeTime: 0))
        case .hold:
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [p(.hapticIntensity, 0.16), p(.hapticSharpness, 0.05)],
                                        relativeTime: d * 0.25))
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [p(.hapticIntensity, 0.12), p(.hapticSharpness, 0.05)],
                                        relativeTime: d * 0.75))
        case .exhale:
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [p(.hapticIntensity, 1), p(.hapticSharpness, 0.05)],
                                        relativeTime: 0, duration: d * 0.95))
            curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 0.24), .init(relativeTime: d * 0.9, value: 0.0),
            ], relativeTime: 0))
        }
        do {
            try? player?.stop(atTime: CHHapticTimeImmediate)
            let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
            let next = try engine.makePlayer(with: pattern)
            try engine.start()
            try next.start(atTime: CHHapticTimeImmediate)
            player = next
        } catch {
            player = nil
        }
    }
}

// MARK: - The logo as light

/// The official InlyLogo with soft #690008 light behind it. `glow` 0...1. No square clip: the light is a radial
/// gradient and shadows on a transparent image.
struct CalmLogoHalo: View {
    var size: CGFloat = 56
    var glow: CGFloat = 0.6

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.55 * glow), InlyCrimson.brand.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: size * 1.1))
                .frame(width: size * 2.4, height: size * 2.4)
                .allowsHitTesting(false)
            InlyAppLogo()
                .frame(width: size, height: size)
                .opacity(0.55 + 0.45 * glow)
                .shadow(color: InlyCrimson.brand.opacity(0.9 * glow), radius: size * 0.18)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The logo breathing slowly on its own (sheets, headers). Reduce Motion: still, with the light only.
struct CalmBreathingHalo: View {
    var size: CGFloat = 56
    var period: Double = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { t in
            let s = reduceMotion ? 0.5 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 2 * .pi / period)
            CalmLogoHalo(size: size, glow: 0.45 + 0.4 * CGFloat(s))
                .scaleEffect(reduceMotion ? 1 : 0.97 + 0.05 * CGFloat(s))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An SF Symbol with a soft #690008 halo, used as the lead of a one-line row.
struct CalmHaloIcon: View {
    var symbol: String
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.55), InlyCrimson.brand.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: size * 0.7))
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .regular))
                .foregroundStyle(HubTheme.fg)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Icon + one short line. VoiceOver reads the line.
struct CalmRow: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(spacing: 14) {
            CalmHaloIcon(symbol: symbol)
            Text(text)
                .font(.inly(17))
                .foregroundStyle(HubTheme.fg.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Privacy Policy summary (screen 01)

/// The short, calm top of the Privacy Policy. Every line is said in the full policy, which stays word for word
/// one tap below. Chats and the journal stay on the iPhone. An encrypted iCloud copy is off until the person turns it on.
/// Shazam, Maps, and For you can also use the network when they are on.
struct CalmPolicySummary: View {
    @Binding var showFull: Bool

    static let rows: [(String, String)] = [
        ("lock.iphone", "Your chats and journal stay on your iPhone. An encrypted iCloud copy is off until you turn it on."),
        ("hand.raised", "No ads. Never sold."),
        ("heart", "Health only if you allow."),
        ("trash", "Delete your data in Settings."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            CalmBreathingHalo(size: 64)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            ForEach(Self.rows, id: \.1) { row in
                CalmRow(symbol: row.0, text: row.1)
            }
            CalmRow(symbol: "stethoscope", text: "Not medical advice. For health concerns, talk to a clinician.")
                .opacity(0.86)
            Button {
                HubHaptics.select()
                withAnimation(HubTheme.ease) { showFull.toggle() }
            } label: {
                Label(showFull ? "Hide the full policy" : "Read the full policy",
                      systemImage: showFull ? "chevron.up" : "doc.text")
                    .font(.inly(16, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .overlay(Capsule().stroke(InlyCrimson.brand, lineWidth: 1.2))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .accessibilityIdentifier("policy.readFull")
            if !showFull {
                Text("Effective November 27, 2026")
                    .font(.inly(13))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
        }
    }
}

// MARK: - Settings › Privacy capability rings (screen 02)

/// One capability as a ring: solid + glow + check = always, dashed + "?" = ask each time, faded = never.
/// Shape, not colour alone, tells them apart, and VoiceOver reads "Photos, Ask each time".
struct CalmAccessRing: View {
    var capability: InlyCapability
    var choice: InlyAccessChoice
    var action: () -> Void

    var body: some View {
        Button(action: { HubHaptics.select(); action() }) {
            VStack(spacing: 8) {
                ZStack {
                    switch choice {
                    case .always:
                        Circle().fill(InlyCrimson.brand.opacity(0.35)).blur(radius: 8)
                        Circle().stroke(InlyCrimson.brand, lineWidth: 2)
                    case .ask:
                        Circle().stroke(HubTheme.fg.opacity(0.7), style: StrokeStyle(lineWidth: 1.4, dash: [3, 4]))
                    case .off:
                        Circle().stroke(HubTheme.fg.opacity(0.18), lineWidth: 1)
                    }
                    Image(systemName: capability.symbol)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(HubTheme.fg.opacity(choice == .off ? 0.35 : 0.95))
                }
                .frame(width: 50, height: 50)
                .overlay(alignment: .bottomTrailing) {
                    Group {
                        switch choice {
                        case .always: Image(systemName: "checkmark.circle.fill").foregroundStyle(HubTheme.fg, InlyCrimson.brand)
                        case .ask: Image(systemName: "questionmark.circle.fill").foregroundStyle(Color.black, HubTheme.fg.opacity(0.8))
                        case .off: EmptyView()
                        }
                    }
                    .font(.system(size: 15))
                    .offset(x: 3, y: 3)
                }
                Text(Self.short(capability))
                    .font(.inly(11))
                    .foregroundStyle(HubTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(capability.title)
        .accessibilityValue(choice.label)
        .accessibilityHint("Opens what Inly SI can do with \(capability.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("privacy.ring.\(capability.rawValue)")
    }

    static func short(_ cap: InlyCapability) -> String {
        cap == .health ? "Health" : (cap == .microphone ? "Mic" : cap.title)
    }
}

// MARK: - Music consent card (screen 03)

/// One consent, one switch, one line, a "More" that holds the original detail word for word.
/// A #690008 glow shows when it's on; the switch state itself is the real signal (not colour alone).
struct CalmConsentCard<More: View>: View {
    var symbol: String
    var title: String
    var line: String
    var leavesPhone: Bool = false
    @Binding var isOn: Bool
    var disabled: Bool = false
    var identifier: String
    @ViewBuilder var more: () -> More
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { isOn }, set: { on in if on { CalmHaptics.warm() }; isOn = on })) {
                HStack(spacing: 12) {
                    CalmHaloIcon(symbol: symbol, size: 32)
                    Text(title)
                        .font(.inly(17, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                    if leavesPhone {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(HubTheme.fg.opacity(0.8))
                            .accessibilityLabel("Leaves this iPhone")
                    }
                }
            }
            .tint(HubTheme.mark)
            .disabled(disabled)
            .accessibilityIdentifier(identifier)
            Text(line)
                .font(.inly(14))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 10) { more() }
                    .padding(.top, 6)
            } label: {
                Text("More")
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg.opacity(0.75))
            }
            .tint(HubTheme.fg.opacity(0.6))
            .accessibilityIdentifier(identifier + ".more")
        }
        .padding(.vertical, 6)
        .listRowBackground(
            ZStack {
                InlySettingsView.card
                if isOn {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(InlyCrimson.brand.opacity(0.9), lineWidth: 1)
                        .shadow(color: InlyCrimson.brand.opacity(0.8), radius: 10)
                }
            }
        )
    }
}

// MARK: - Weekly check-in mood (screen 05)

/// One-tap mood on the weekly check-in. Optional, never required. Stored only on this iPhone, in Inly's
/// encrypted on-device store (not UserDefaults, so not in a plain backup), never sent anywhere.
@MainActor
enum WeeklyCheckInMood {
    static let key = "inly.weeklyCheckIn.mood.v1"
    private static var memory: [String: Int] = [:]

    static let labels = ["Heavy", "Low", "Okay", "Good", "Bright"]

    private static func dayKey(_ monday: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: monday)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func load() -> [String: Int] {
        if let data = InlyProtectedPrefs.data(forKey: key),
           let map = try? JSONDecoder().decode([String: Int].self, from: data) {
            return map.merging(memory) { _, new in new }
        }
        return memory
    }

    static func mood(for monday: Date) -> Int? { load()[dayKey(monday)] }

    static func set(_ level: Int?, for monday: Date) {
        var map = load()
        map[dayKey(monday)] = level
        memory = map
        if let data = try? JSONEncoder().encode(map) {
            // If the encrypted store can't be opened right now, the mood stays in memory only.
            InlyProtectedPrefs.setData(map.isEmpty ? nil : data, forKey: key)
        }
    }

    /// Delete all my data.
    static func clearAll() {
        memory = [:]
        InlyProtectedPrefs.remove(key)
    }
}

/// Five orbs from dim to bright. Tap one to set, tap it again to clear. Each orb is a labelled button.
/// Reduce Motion: no growing halo, the brightness still says which is chosen.
struct CalmMoodOrbs: View {
    @Binding var level: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                let chosen = level == i
                let base = 0.18 + 0.2 * Double(i)
                Button {
                    CalmHaptics.orb(i)
                    withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7)) {
                        level = chosen ? nil : i
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(min(1, base + 0.25)), InlyCrimson.brand.opacity(base * 0.4)],
                                                 center: .center, startRadius: 0, endRadius: 22))
                        Circle().stroke(HubTheme.fg.opacity(chosen ? 0.9 : 0.14), lineWidth: chosen ? 1.6 : 1)
                        if chosen {
                            Circle().fill(Color.white.opacity(0.85)).frame(width: 5, height: 5)
                        }
                    }
                    .frame(width: 26 + CGFloat(i) * 4, height: 26 + CGFloat(i) * 4)
                    .shadow(color: InlyCrimson.brand.opacity(chosen ? 0.95 : 0.25 * Double(i) / 4), radius: chosen ? 14 : 6)
                    .scaleEffect(chosen && !reduceMotion ? 1.12 : 1)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mood: \(WeeklyCheckInMood.labels[i])")
                .accessibilityValue(chosen ? "Selected" : "")
                .accessibilityAddTraits(chosen ? [.isSelected] : [])
                .accessibilityHint("Optional. Stays on this iPhone.")
                .accessibilityIdentifier("weeklyCheckIn.mood.\(i)")
            }
        }
    }
}

/// Sun to moon with a dot at the usually-free time. VoiceOver: "Usually free around 8:10 PM".
struct CalmDayArc: View {
    var time: Date

    private var fraction: CGFloat {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let minutes = CGFloat((c.hour ?? 12) * 60 + (c.minute ?? 0))
        return min(1, max(0, (minutes - 6 * 60) / (18 * 60)))   // 6 AM ... midnight
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sun.max").font(.system(size: 13)).foregroundStyle(HubTheme.muted)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(HubTheme.fg.opacity(0.18)).frame(height: 1)
                    Circle()
                        .fill(HubTheme.fg)
                        .frame(width: 9, height: 9)
                        .shadow(color: InlyCrimson.brand, radius: 6)
                        .offset(x: fraction * (geo.size.width - 9))
                    Text(time, format: .dateTime.hour().minute())
                        .font(.inly(11))
                        .foregroundStyle(HubTheme.muted)
                        .fixedSize()
                        .offset(x: max(0, fraction * (geo.size.width - 9) - 18), y: 16)
                }
                .frame(height: geo.size.height)
            }
            .frame(height: 12)
            Image(systemName: "moon").font(.system(size: 13)).foregroundStyle(HubTheme.muted)
        }
        .padding(.bottom, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Usually free around \(time.formatted(date: .omitted, time: .shortened))")
    }
}

// MARK: - Onboarding stages (screen 06)

/// Inly SI coach card: the logo, and a dot that drifts left leaving a soft trail. Reduce Motion: still dots.
struct CalmSwipeStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 34) {
            CalmBreathingHalo(size: 72)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { t in
                let p = reduceMotion ? 0.5 : (t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4)) / 2.4
                ZStack {
                    ForEach(0..<5, id: \.self) { i in
                        Circle()
                            .fill(HubTheme.fg.opacity(0.85 - Double(i) * 0.16))
                            .frame(width: 10 - CGFloat(i), height: 10 - CGFloat(i))
                            .offset(x: 60 - CGFloat(p) * 120 + CGFloat(i) * 14)
                    }
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(InlyCrimson.brand)
                        .offset(x: -84)
                }
                .frame(width: 200, height: 20)
                .opacity(reduceMotion ? 1 : (p < 0.85 ? 1 : 1 - (p - 0.85) / 0.15))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// "On this iPhone" coach card: the logo and three glyphs (notes, sunrise, lock).
struct CalmOnPhoneStage: View {
    var body: some View {
        VStack(spacing: 36) {
            CalmBreathingHalo(size: 72)
            HStack(spacing: 34) {
                CalmHaloIcon(symbol: "note.text", size: 46)
                CalmHaloIcon(symbol: "sunrise", size: 46)
                CalmHaloIcon(symbol: "lock", size: 46)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory, Future Self and Calm")
    }
}

// MARK: - Calm breathing screen (Ry, 3:20 AM steer)

/// Black, the official logo in the centre breathing 4 s in, 4 s hold, 4 s out (scale ~0.96–1.05 and glow), a soft
/// #690008 light with no square clip, no words. Reduce Motion: no scale, the light still breathes.
struct CalmLogoBreath: View {
    var session: CalmSession
    var reduceMotion: Bool
    var beatGlow: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.1 : 1 / 30, paused: false)) { t in
            let span = max(0.1, session.phaseRange.upperBound.timeIntervalSince(session.phaseRange.lowerBound))
            let raw = min(1, max(0, t.date.timeIntervalSince(session.phaseRange.lowerBound) / span))
            let v = Self.look(session.phase, CGFloat(raw), now: t.date)
            let glow = min(1, v.glow + CGFloat(beatGlow) * 0.5)
            ZStack {
                // Room light: wide, very soft, never clipped.
                Circle()
                    .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.42 * glow), InlyCrimson.brand.opacity(0.10 * glow), .clear],
                                         center: .center, startRadius: 0, endRadius: 300))
                    .frame(width: 620, height: 620)
                    .blur(radius: 20)
                // Close light around the mark.
                Circle()
                    .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(0.55 * glow), .clear],
                                         center: .center, startRadius: 0, endRadius: 130))
                    .frame(width: 280, height: 280)
                InlyAppLogo()
                    .frame(width: 200, height: 200)
                    .opacity(0.72 + 0.28 * glow)
                    .shadow(color: InlyCrimson.brand.opacity(0.95 * glow), radius: 18)
                    .shadow(color: InlyCrimson.brand.opacity(0.6 * glow), radius: 44)
                    .scaleEffect(reduceMotion ? 1 : v.scale)
            }
            .allowsHitTesting(false)
        }
        .accessibilityElement()
        .accessibilityLabel("Breathing")
        .accessibilityValue(session.phase.label)
        .accessibilityIdentifier("calm.logo")
    }

    static func look(_ phase: CalmBreathPhase, _ p: CGFloat, now: Date) -> (scale: CGFloat, glow: CGFloat) {
        let e = p * p * (3 - 2 * p)
        switch phase {
        case .inhale: return (0.96 + 0.09 * e, 0.35 + 0.65 * e)
        case .hold:
            let w = CGFloat(0.5 + 0.5 * sin(now.timeIntervalSinceReferenceDate * .pi))
            return (1.05, 0.92 + 0.08 * w)
        case .exhale: return (1.05 - 0.09 * e, 1 - 0.65 * e)
        }
    }
}

/// The public calm screen. Audio and whispers keep working (CalmSession plays them); the caption is not shown so
/// the screen has no words, but VoiceOver still hears each line.
struct CalmBreathScreen: View {
    var onEnd: () -> Void
    @State private var session = CalmSession.shared
    @State private var music = InlyMusic.shared
    @State private var haptics = CalmBreathHaptics()
    @State private var showSound = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CalmLogoBreath(session: session, reduceMotion: reduceMotion,
                           beatGlow: music.consent.calmFollowsMusic ? music.glow : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if CalmWhisperScript.speaks(in: session.kind) {
                VStack {
                    Spacer()
                    CalmWhisperWave(speaking: session.isSpeaking, reduceMotion: reduceMotion)
                        .opacity(0.7)
                        .padding(.bottom, 150)
                        .accessibilityHidden(true)
                }
            }
        }
        .overlay(alignment: .bottom) { endButton.padding(.bottom, 36) }
        .overlay(alignment: .topTrailing) {
            Button { showSound = true } label: {
                Image(systemName: CalmAudioPrefs.silence ? "speaker.slash" : "speaker.wave.2")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(HubTheme.fg.opacity(0.7))
                    .frame(width: 44, height: 44)
                    .hubGlass(.regular, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 20)
            .padding(.top, 8)
            .accessibilityLabel("Sound")
            .accessibilityIdentifier("calm.sound")
        }
        .sheet(isPresented: $showSound) { CalmSoundSettings().hubSheetChrome() }
        .onAppear {
            if !session.isActive || session.kind != .breathing {
                session.start(kind: .breathing)
            }
            if music.consent.calmFollowsMusic { music.startListening() }
            haptics.start()
            haptics.play(session.phase, duration: session.phaseRange.upperBound.timeIntervalSinceNow)
        }
        .onDisappear {
            music.stopListening()
            haptics.stop()
        }
        // No per-phase select tick: the breath is felt through the Core Haptics swell, pulse and fade.
        .onChange(of: session.phase) { _, phase in
            haptics.play(phase, duration: session.phaseRange.upperBound.timeIntervalSinceNow)
        }
        .onChange(of: session.whisperLine) { _, line in
            if let line, !line.isEmpty, UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: line)
            }
        }
        .onChange(of: session.isActive) { _, active in
            if !active { haptics.stop(); onEnd() }
        }
        .preferredColorScheme(.dark)
    }

    /// End: an icon, with a faint ring that empties as the session runs (time without numbers).
    private var endButton: some View {
        Button {
            haptics.stop()
            session.end()
            onEnd()
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { t in
                let total = max(1, session.sessionRange.upperBound.timeIntervalSince(session.sessionRange.lowerBound))
                let left = max(0, session.sessionRange.upperBound.timeIntervalSince(t.date))
                ZStack {
                    Circle().stroke(HubTheme.fg.opacity(0.10), lineWidth: 1.5)
                    Circle()
                        .trim(from: 0, to: CGFloat(left / total))
                        .stroke(InlyCrimson.brand, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(HubTheme.fg.opacity(0.8))
                }
                .frame(width: 56, height: 56)
                .hubGlass(.regular, in: Circle())
            }
        }
        .buttonStyle(.plain)
        .frame(width: 64, height: 64)
        .contentShape(Circle())
        .accessibilityLabel("End breathing")
        .accessibilityValue(Self.minutesLeft(session.sessionRange.upperBound))
        .accessibilityIdentifier("calm.end")
    }

    static func minutesLeft(_ end: Date) -> String {
        let m = max(0, Int((end.timeIntervalSinceNow / 60).rounded(.up)))
        return m == 1 ? "1 minute left" : "\(m) minutes left"
    }
}
#endif
