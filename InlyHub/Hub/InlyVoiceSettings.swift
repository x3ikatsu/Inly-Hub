// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI's on-device voice. The voice bundled for Calm is Phonon 31M Zoey
// (Apache-2.0), used for the pre-recorded lines during Calm.

import AVFoundation
import SwiftUI

enum InlyVoiceID: String, CaseIterable, Identifiable, Sendable {
    /// The on-device Inly SI voice (Phonon 31M Zoey in Calm).
    case inly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inly: return "Inly SI"
        }
    }

    var detail: String {
        switch self {
        case .inly: return String(localized: "On this iPhone. The same voice Inly SI uses during Calm.")
        }
    }
}

enum InlyVoicePrefs {
    static let idKey = InlySettingsKey.voiceID.rawValue

    static var id: InlyVoiceID {
        get { InlyVoiceID(rawValue: UserDefaults.standard.string(forKey: idKey) ?? "") ?? .inly }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: idKey) }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: idKey)
    }
}

/// Settings: pick Inly SI's on-device voice, preview it, and reach the Calm voice levels.
struct InlyVoiceSettingsView: View {
    @State private var selected = InlyVoicePrefs.id
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var showCalmSound = false

    var body: some View {
        Form {
            Section {
                ForEach(InlyVoiceID.allCases) { voice in
                    Button {
                        selected = voice
                        InlyVoicePrefs.id = voice
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(voice.title)
                                    .font(.inly(17, weight: .medium))
                                    .foregroundStyle(HubTheme.fg)
                                Text(voice.detail)
                                    .font(.inly(14))
                                    .foregroundStyle(HubTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if selected == voice {
                                Image(systemName: "checkmark")
                                    .font(.inly(15, weight: .semibold))
                                    .foregroundStyle(DailyInk.accent)
                            }
                        }
                    }
                    .accessibilityIdentifier("voice.choice.\(voice.rawValue)")
                    .accessibilityAddTraits(selected == voice ? [.isSelected, .isButton] : .isButton)
                }
                Button(playing ? "Playing preview" : "Preview") {
                    preview()
                }
                .foregroundStyle(HubTheme.fg)
                .accessibilityIdentifier("voice.preview")
                .disabled(playing)
            } header: {
                Text("Inly SI's voice")
            } footer: {
                Text("Inly SI uses this voice on this iPhone. It is never sent away, and it is not a cloud voice. Reading any reply aloud will be available once this same voice can speak any line here. Until then, it is used for the pre-recorded lines during Calm.")
            }
            Section {
                Button("Voice and weather") { showCalmSound = true }
                    .foregroundStyle(HubTheme.fg)
                    .accessibilityIdentifier("voice.calmSound")
            } header: {
                Text("During Calm")
            } footer: {
                Text("Separate voice and weather levels, and a silence switch. Silence is always available.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showCalmSound) {
            CalmSoundSettings()
                .hubSheetChrome()
        }
        .onDisappear { stop() }
    }

    private func preview() {
        stop()
        guard let url = Bundle.main.url(forResource: "calmvoice_open", withExtension: "m4a") else { return }
        InlyAudioSession.activate({ session in
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        }) { ok in
            if ok { play(url) } else { playing = false }
        }
    }

    private func play(_ url: URL) {
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.volume = InlyTestAudio.muted ? 0 : 0.7
            p.prepareToPlay()
            p.play()
            player = p
            playing = true
            let duration = p.duration
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(0.3, duration)))
                if player === p { stop() }
            }
        } catch {
            playing = false
        }
    }

    private func stop() {
        player?.stop()
        player = nil
        playing = false
    }
}
