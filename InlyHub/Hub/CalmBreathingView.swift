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
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer(minLength: 12)
                BreathingLogoIndicator(session: session, reduceMotion: reduceMotion, beatGlow: music.consent.calmFollowsMusic ? music.glow : 0)
                    .frame(width: 240, height: 240)
                    .frame(maxWidth: .infinity)
                Text(session.phase.label)
                    .font(.inly(15, weight: .medium))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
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
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .multilineTextAlignment(.center)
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
                    .font(.system(size: 17, weight: .medium))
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
            Canvas { ctx, size in
                InlyNeonMark.drawBreathing(&ctx, in: size, fill: values.fill, glow: min(1.25, values.glow + CGFloat(beatGlow) * 1.6), pulse: values.pulse)
            }
            .opacity(values.opacity)
            .scaleEffect(reduceMotion ? 1 : values.pulse)
        }
        .accessibilityLabel("Breathing indicator, \(session.phase.label)")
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
