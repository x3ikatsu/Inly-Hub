// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// In-app breathing session. The logo is the indicator. Starts and ends the Live Activity; does not touch Bloodbook's renderer.

import SwiftUI

struct CalmBreathingView: View {
    var onEnd: () -> Void
    @State private var session = CalmSession.shared
    @State private var music = InlyMusic.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSound = false

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        // 271074 (Ry 3:20 AM): black, the official logo breathing with soft #690008 light, no words, Core Haptics,
        // End as an icon. Admin keeps `legacyBody` unchanged.
        CalmBreathScreen(onEnd: onEnd)
        #endif
    }

    private var legacyBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer(minLength: 12)
                BreathingLogoIndicator(session: session, reduceMotion: reduceMotion, beatGlow: music.consent.calmFollowsMusic ? music.glow : 0)
                    .frame(width: 240, height: 240)
                    .frame(maxWidth: .infinity)
                #if INLY_ADMIN
                Text(session.phase.label)
                    .font(.inly(15, weight: .medium))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                #else
                // 271059: no small grey HOLD/EXHALE tag. The logo shows the phase; this is a plain, readable guide.
                Text(Self.guide(session.phase))
                    .font(.inly(22, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: session.phase)
                    .accessibilityIdentifier("calm.guide")
                #endif
                if CalmWhisperScript.speaks(in: session.kind) {
                    VStack(spacing: 10) {
                        CalmWhisperWave(speaking: session.isSpeaking, reduceMotion: reduceMotion)
                        // Caption of the whisper, so it can be read as well as heard.
                        Text(session.whisperLine ?? " ")
                            .font(.inly(17))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 44)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: session.whisperLine)
                            .accessibilityIdentifier("calm.whisperLine")
                    }
                }
                if music.consent.calmFollowsMusic, let song = music.song, music.isPlaying {
                    Label("Pacing to \(song.title)", systemImage: "music.note")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                        .lineLimit(1)
                        .transition(.opacity)
                }
                Text(timerInterval: session.sessionRange, countsDown: true)
                    .monospacedDigit()
                    #if INLY_ADMIN
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.7))
                    #else
                    .font(.system(size: 20, weight: .medium, design: .rounded))   // 271059: readable (was 15 pt at 70%)
                    .foregroundStyle(Color.white.opacity(0.88))
                    #endif
                    .multilineTextAlignment(.center)
                    .accessibilityLabel("Time left")
                Button {
                    session.end()
                    onEnd()
                } label: {
                    Text("End")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 10)
                        .hubGlass(.regular, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End")
                Spacer(minLength: 24)
            }
            .padding(.horizontal, 28)
        }
        .overlay(alignment: .topTrailing) {
            Button { showSound = true } label: {
                Image(systemName: CalmAudioPrefs.silence ? "speaker.slash" : "speaker.wave.2")
                    .font(.inlyText(17, weight: .medium, admin: .system(size: 17, weight: .medium)))
                    .foregroundStyle(HubTheme.fg)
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
        }
        .onDisappear { music.stopListening() }
        .onChange(of: session.phase) { _, _ in
            HubHaptics.select()
        }
        .onChange(of: session.isActive) { _, active in
            if !active { onEnd() }
        }
        .preferredColorScheme(.dark)
    }
}

/// The Inly mark fills, swells and dims with the breath. Reduce Motion keeps scale still and uses fill + opacity only.
extension CalmBreathingView {
    /// Sentence-case guide under the logo (public).
    static func guide(_ phase: CalmBreathPhase) -> String {
        switch phase {
        case .inhale: return String(localized: "Breathe in")
        case .hold: return String(localized: "Stay with it")
        case .exhale: return String(localized: "Breathe out")
        }
    }
}

struct BreathingLogoIndicator: View {
    var session: CalmSession
    var reduceMotion: Bool
    /// Mic mode bass glow (0 when off). Adds light only; the breath shape is unchanged.
    var beatGlow: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.12 : 1 / 30, paused: false)) { timeline in
            let now = timeline.date
            let start = session.phaseRange.lowerBound
            let end = session.phaseRange.upperBound
            let span = max(0.1, end.timeIntervalSince(start))
            let progress = min(1, max(0, now.timeIntervalSince(start) / span))
            let values = Self.look(phase: session.phase, progress: progress, now: now, reduceMotion: reduceMotion)
            #if INLY_ADMIN
            Canvas { ctx, size in
                InlyNeonMark.drawBreathing(&ctx, in: size, fill: values.fill, glow: min(1.25, values.glow + CGFloat(beatGlow) * 1.6), pulse: values.pulse)
            }
            .opacity(values.opacity)
            .scaleEffect(reduceMotion ? 1 : values.pulse)
            #else
            // 271059: the heavy, crisp logo. In: swells (0.9 -> 1.06) and brightens while crimson fills out from the
            // crossing. Hold: full, pulsing softly. Out: crimson drains back to the crossing as it dims and settles.
            let v = Self.heavyLook(phase: session.phase, progress: progress, now: now, reduceMotion: reduceMotion)
            Canvas { ctx, size in
                InlyNeonMark.drawBreathingHeavy(&ctx, in: size, fill: v.fill, light: min(1, v.light + CGFloat(beatGlow)))
            }
            .opacity(v.opacity)
            .scaleEffect(reduceMotion ? 1 : v.scale)
            #endif
        }
        .accessibilityLabel("Breathing indicator, \(session.phase.label)")
    }

    static func heavyLook(phase: CalmBreathPhase, progress p: CGFloat, now: Date, reduceMotion: Bool) -> (fill: CGFloat, light: CGFloat, scale: CGFloat, opacity: CGFloat) {
        let e = p * p * (3 - 2 * p)   // ease in-out
        switch phase {
        case .inhale:
            return (e, 0.25 + 0.75 * e, 0.9 + 0.16 * e, 0.78 + 0.22 * e)
        case .hold:
            let wave = reduceMotion ? 0 : CGFloat(0.5 + 0.5 * sin(now.timeIntervalSinceReferenceDate * 2 * .pi / 2))
            return (1, 0.8 + 0.2 * wave, 1.06 + 0.015 * wave, 1)
        case .exhale:
            return (1 - e, 1 - 0.85 * e, 1.06 - 0.16 * e, 1 - 0.22 * e)
        }
    }

    private static func look(phase: CalmBreathPhase, progress: CGFloat, now: Date, reduceMotion: Bool) -> (fill: CGFloat, glow: CGFloat, pulse: CGFloat, opacity: CGFloat) {
        switch phase {
        case .inhale:
            return (progress, 0.55 + 0.45 * progress, reduceMotion ? 1 : 0.92 + 0.14 * progress, 0.72 + 0.28 * progress)
        case .hold:
            let wave = 0.5 + 0.5 * sin(now.timeIntervalSinceReferenceDate * 2.2)
            return (1, 0.88 + 0.12 * (reduceMotion ? 0 : CGFloat(wave)), reduceMotion ? 1 : 1 + 0.03 * CGFloat(wave), 1)
        case .exhale:
            return (1 - progress, 0.95 - 0.5 * progress, reduceMotion ? 1 : 1.06 - 0.14 * progress, 1 - 0.28 * progress)
        }
    }
}

struct BreathingOfferCard: View {
    var onBegin: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A short breathing session is ready, on this iPhone.")
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(action: onBegin) {
                    Label("Begin breathing", systemImage: "lungs.fill")
                }
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .symbolRenderingMode(.monochrome)
                Button("Not now", action: onDismiss)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
