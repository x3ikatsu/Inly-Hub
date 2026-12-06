// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

// Focus on me chrome: intro, mini bar, wrap-up, and the host hooked from HubRootView.
// Thin glowing red on black. Admin preview only.

import SwiftData
import SwiftUI

struct FocusOnMeHost: ViewModifier {
    @Bindable private var session = FocusOnMeSession.shared
    @Environment(\.modelContext) private var modelContext
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if session.showsMiniBar {
                    FocusOnMeBar()
                        .padding(.horizontal, 14)
                        // Tab bar + bottom accessory sit under this; keep the bar just above them.
                        .padding(.bottom, 96)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .animation(HubTheme.snappy, value: session.showsMiniBar)
            .overlay {
                if case .intro = session.phase {
                    FocusOnMeScrim { FocusOnMeIntroCard() }
                        .zIndex(30)
                } else if case .wrapping = session.phase {
                    FocusOnMeScrim { FocusOnMeWrapUp(modelContext: modelContext) }
                        .zIndex(30)
                } else if case .unavailable(let error) = session.phase {
                    FocusOnMeScrim { FocusOnMeUnavailableCard(error: error) }
                        .zIndex(30)
                }
            }
            #if DEBUG
            .onAppear {
                if let shot = UserDefaults.standard.string(forKey: "inlyFocusOnMeShot") {
                    session.prepareShot(shot)
                }
            }
            #endif
    }
}

private struct FocusOnMeScrim<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            content
                .padding(.horizontal, 18)
        }
        .transition(.opacity)
    }
}

// MARK: - Mini bar

struct FocusOnMeBar: View {
    @Bindable private var session = FocusOnMeSession.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mic.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(HubTheme.markHot)
                .shadow(color: HubTheme.markHot.opacity(0.8), radius: 5)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Focus on me")
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
                TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
                    Text(statusLine(at: context.date))
                        .font(.inly(12))
                        .foregroundStyle(HubTheme.muted)
                        .lineLimit(1)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            Button {
                HubHaptics.select()
                session.stop()
            } label: {
                Text("Stop")
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(HubTheme.mark, in: Capsule())
                    .shadow(color: HubTheme.markHot.opacity(0.55), radius: 5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop Focus on me")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.92), in: Capsule())
        .overlay(
            Capsule()
                .stroke(HubTheme.mark.opacity(0.7), lineWidth: 0.6)
                .shadow(color: HubTheme.markHot.opacity(0.45), radius: 6)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focusOnMe.bar")
    }

    private func statusLine(at date: Date) -> String {
        if case .starting = session.phase { return "Starting…" }
        let elapsed = max(0, date.timeIntervalSince(session.startedAt))
        let m = Int(elapsed) / 60
        let s = Int(elapsed) % 60
        return "Listening  ·  " + String(format: "%d:%02d", m, s)
    }
}

// MARK: - Intro

struct FocusOnMeIntroCard: View {
    @Bindable private var session = FocusOnMeSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .foregroundStyle(HubTheme.markHot)
                    .shadow(color: HubTheme.markHot.opacity(0.8), radius: 6)
                Text("Focus on me")
                    .font(.inly(20, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
            }
            Text("Talk about your day, what's on your mind, or what you want. Inly SI listens on this iPhone and turns your words into a few notes.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.fg.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Text("The recording is deleted when you stop, unless you choose to keep it. Nothing is sent away.")
                .font(.inly(14))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    session.cancelIntro()
                } label: {
                    Text("Not now")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    HubHaptics.select()
                    Task { await session.confirmIntroAndStart() }
                } label: {
                    Text("Start")
                        .font(.inly(15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(HubTheme.mark, in: Capsule())
                        .shadow(color: HubTheme.markHot.opacity(0.55), radius: 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(HubTheme.mark.opacity(0.7), lineWidth: 0.6)
                .shadow(color: HubTheme.markHot.opacity(0.4), radius: 8)
        )
        .accessibilityIdentifier("focusOnMe.intro")
    }
}

// MARK: - Unavailable

struct FocusOnMeUnavailableCard: View {
    var error: FocusOnMeListenError
    @Bindable private var session = FocusOnMeSession.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.inly(20, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(bodyText)
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                session.dismissUnavailable()
            } label: {
                Text("OK")
                    .font(.inly(15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(HubTheme.mark, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(HubTheme.mark.opacity(0.7), lineWidth: 0.6)
        )
        .accessibilityIdentifier("focusOnMe.unavailable")
    }

    private var title: String {
        switch error {
        case .unavailable: return "Can't start Focus on me"
        case .micDenied: return "Microphone is off"
        case .speechDenied: return "Speech recognition is off"
        }
    }

    private var bodyText: String {
        switch error {
        case .unavailable:
            return "On-device speech recognition isn't available for this language on this iPhone. Inly won't use a network speech service, so Focus on me can't start."
        case .micDenied:
            return "Focus on me needs the microphone. You can turn it on for Inly in iOS Settings."
        case .speechDenied:
            return "Focus on me turns speech into text on this iPhone. You can allow speech recognition for Inly in iOS Settings."
        }
    }
}

// MARK: - Wrap-up

struct FocusOnMeWrapUp: View {
    var modelContext: ModelContext
    @Bindable private var session = FocusOnMeSession.shared

    var body: some View {
        let extraction = session.extraction
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Focus on me")
                    .font(.inly(20, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)

                if let crisis = extraction?.crisis {
                    crisisCard(veteran: crisis.veteranContext)
                }

                if let notes = extraction?.notes, !notes.isEmpty {
                    Text(notes.count == 1 ? "One note from this time" : "\(notes.count) notes from this time")
                        .font(.inly(13, weight: .semibold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(HubTheme.muted)
                    ForEach(notes) { note in
                        noteCard(note)
                    }
                } else if extraction?.crisis == nil {
                    Text("Nothing to keep from this time. Inly is staying quiet.")
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                }

                Toggle("Keep the recording", isOn: $session.keepAudioThisTime)
                    .tint(HubTheme.mark)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.fg)
                Text("Off by default. When this is off, Inly deletes the recording and keeps only the notes. Everything stays on this iPhone.")
                    .font(.inly(12))
                    .foregroundStyle(HubTheme.dim)

                if let step = extraction?.step, let label = step.label, extraction?.crisis == nil {
                    Button {
                        session.finish(modelContext: modelContext) { chosen in
                            NotificationCenter.default.post(name: .inlyFocusOnMeNextStep, object: chosen)
                        }
                    } label: {
                        Text(label)
                            .font(.inly(15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(HubTheme.mark, in: Capsule())
                            .shadow(color: HubTheme.markHot.opacity(0.5), radius: 6)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    session.finish(modelContext: modelContext) { _ in }
                } label: {
                    Text("Done")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: 560)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(HubTheme.mark.opacity(0.7), lineWidth: 0.6)
                .shadow(color: HubTheme.markHot.opacity(0.4), radius: 8)
        )
        .accessibilityIdentifier("focusOnMe.wrapup")
    }

    private func crisisCard(veteran: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(CrisisResource.title)
                .font(.inly(16, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(CrisisResource.body)
                .font(.inly(14))
                .foregroundStyle(HubTheme.fg.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            if veteran {
                Text("Military/Veterans Crisis Line: dial 988 then press 1")
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
            }
            Link("Call 988", destination: URL(string: "tel:988")!)
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(HubTheme.markHot)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(HubTheme.mark.opacity(0.85), lineWidth: 0.7)
                .shadow(color: HubTheme.markHot.opacity(0.5), radius: 6)
        )
        .accessibilityIdentifier("focusOnMe.crisis")
    }

    private func noteCard(_ note: FocusOnMeDraftNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(note.text)
                .font(.inly(15))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            SourceTag(info: source(for: note))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func source(for note: FocusOnMeDraftNote) -> SourceConfidence {
        SourceConfidence(
            sources: [
                InlySource(
                    kind: .memory,
                    name: "Focus on me",
                    detail: "From your Focus on me time, turned into text on this iPhone. Your words: “\(note.excerpt)”",
                    at: session.startedAt
                )
            ],
            confidence: InlyConfidence(score: note.confidence),
            why: "Taken from your own words in this Focus on me time. Nothing was sent away."
        )
    }
}

extension Notification.Name {
    static let inlyFocusOnMeNextStep = Notification.Name("com.inly.hub.admin.focusOnMe.nextStep")
}
