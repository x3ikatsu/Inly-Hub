// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Settings › Music, the chat's music cards, and the Bloodbook bass glow.

import SwiftData
import SwiftUI

// MARK: - Settings › Music

struct MusicSettingsView: View {
    @State private var music = InlyMusic.shared
    @State private var asking: Ask?
    @AppStorage(BBSIFeedView.reduceFlashingKey) private var reduceFlashing = false
    @State private var confirmClearSky = false
    @Environment(\.scenePhase) private var scenePhase

    private enum Ask: Identifiable {
        case music, mic, worldwide
        var id: Int { hashValue }
    }

    var body: some View {
        content
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Music")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            music.refreshSystem()
            #if DEBUG
            switch UserDefaults.standard.string(forKey: InlySettingsKey.musicAsk.rawValue) {
            case "music": asking = .music
            case "mic": asking = .mic
            case "worldwide": asking = .worldwide
            default: break
            }
            #endif
        }
        .onChange(of: scenePhase) { _, p in if p == .active { music.refreshSystem() } }
        .confirmationDialog("Clear the kept sky?", isPresented: $confirmClearSky, titleVisibility: .visible) {
            Button("Clear kept sky", role: .destructive) { HubHaptics.warning(); BBSIStore.standard.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Next time, a new sky starts.")
        }
        .sheet(item: $asking) { ask in
            MusicAskSheet(kind: ask == .music ? .music : (ask == .mic ? .mic : .worldwide)) { yes in
                asking = nil
                guard yes else { return }
                Task {
                    switch ask {
                    case .music: await music.setAppleMusic(true)
                    case .mic: await music.setMic(true)
                    case .worldwide: music.set(\.recognizeWorldwide, true)
                    }
                }
            }
            .presentationDetents([.height(360)])
            .hubSheetChrome()
        }
    }

    @ViewBuilder
    private var content: some View {
        #if INLY_ADMIN
        legacyForm
        #else
        calmForm
        #endif
    }

    private var legacyForm: some View {
        Form {
            if music.consent.canReadMusic {
                Section {
                    MusicNowPlayingRow(song: music.song, mood: music.mood, playing: music.isPlaying, listening: music.mic.isListening)
                }
            }

            Section {
                Toggle("Apple Music", isOn: Binding(
                    get: { music.consent.appleMusicOn && music.consent.appleMusicSystem == .granted },
                    set: { on in
                        if on, music.consent.appleMusicSystem != .granted { asking = .music }
                        else { Task { await music.setAppleMusic(on) } }
                    }
                ))
                .tint(HubTheme.mark)
                Toggle("Inly SI can play, pause, skip and queue", isOn: binding(\.siControlsMusic))
                    .tint(HubTheme.mark)
                    .disabled(!music.consent.canReadMusic)
                Toggle("Calm breathing follows the music", isOn: binding(\.calmFollowsMusic))
                    .tint(HubTheme.mark)
                    .disabled(!music.consent.canReadMusic)
                systemLine(music.consent.appleMusicSystem, name: String(localized: "Apple Music"))
            } header: {
                Text("Apple Music")
            } footer: {
                Text("Inly reads the song that's playing, your recent plays and your library on this iPhone. Apple Music keeps the audio itself locked, so Inly only sees song info like genre and length. Playlists are only saved after you say yes, and every action has Undo.")
            }

            Section {
                Toggle("Listen to music in the room", isOn: Binding(
                    get: { music.consent.micOn && music.consent.micSystem == .granted },
                    set: { on in
                        if on, music.consent.micSystem != .granted { asking = .mic }
                        else { Task { await music.setMic(on) } }
                    }
                ))
                .tint(HubTheme.mark)
                if MusicMic.localCatalog() != nil {
                    Toggle("Recognize bundled songs (on this iPhone)", isOn: binding(\.recognizeSongs))
                        .tint(HubTheme.mark)
                        .disabled(!music.consent.canListen)
                }
                Toggle("Recognize any song nearby (Shazam)", isOn: Binding(
                    get: { music.consent.recognizeWorldwide },
                    set: { on in
                        if on { asking = .worldwide } else { music.set(\.recognizeWorldwide, false) }
                    }
                ))
                    .tint(HubTheme.mark)
                    .disabled(!music.consent.canListen)
                note(String(localized: "Shazam makes a short fingerprint of the song on this iPhone and sends only that fingerprint to Apple to name it. No audio is sent or saved. Everything else in Mic mode stays on this iPhone."))
                if case .headphones = music.mic.state {
                    note(String(localized: "Headphones are connected, so the mic can't hear the music. Play it through the speaker."))
                } else if case .unavailable(let why) = music.mic.state {
                    note(why)
                }
                systemLine(music.consent.micSystem, name: String(localized: "Microphone"))
            } header: {
                Text("Mic mode")
            } footer: {
                Text("Only while Bloodbook or Calm is open. The mic hears music playing out loud and turns the bass into light on this iPhone. Audio is never recorded or saved. It works through speakers, not headphones.")
            }

            Section {
                Toggle("Bloodbook sky follows the song", isOn: binding(\.bloodbookReacts))
                    .tint(HubTheme.mark)
                    .disabled(!music.consent.canReadMusic && !music.consent.canListen)
                Toggle("Reduce flashing", isOn: $reduceFlashing)
                    .tint(HubTheme.mark)
                Button("Clear kept Bloodbook sky", role: .destructive) { confirmClearSky = true }
                    .disabled(!BBSIStore.standard.hasStay)
            } header: {
                Text("Bloodbook")
            } footer: {
                Text("The weather leans toward the song's mood. With Mic mode, rain swells with the bass and strong hits bring lightning, never more than once every 4 seconds. Reduce flashing, Dim Flashing Lights and Reduce Motion keep lightning soft and slow. With everything off, Bloodbook plays its own sky. A kept sky (Stay) is saved only on this iPhone.")
            }
        }
    }

    private func binding(_ key: WritableKeyPath<MusicConsent, Bool>) -> Binding<Bool> {
        Binding(get: { music.consent[keyPath: key] }, set: { music.set(key, $0) })
    }

    @ViewBuilder
    private func systemLine(_ s: MusicConsent.System, name: String) -> some View {
        switch s {
        case .denied: note("\(name) is turned off for Inly in iOS Settings. Inly keeps working without it.")
        case .restricted: note("\(name) is restricted on this iPhone.")
        default: EmptyView()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.inly(13))
            .foregroundStyle(HubTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if !INLY_ADMIN
// MARK: 271074 calm Settings › Music (mockup 03)
// One card per consent: one switch (all start off), one plain line, and More with the original detail word for word.
// Shazam carries an arrow glyph because it is the one that sends something (a fingerprint) to Apple.
extension MusicSettingsView {
    var calmForm: some View {
        Form {
            if music.consent.canReadMusic {
                Section {
                    MusicNowPlayingRow(song: music.song, mood: music.mood, playing: music.isPlaying, listening: music.mic.isListening)
                }
            }

            Section {
                CalmConsentCard(symbol: "music.note", title: String(localized: "Apple Music"), line: String(localized: "Sees song info, never the audio."),
                                isOn: Binding(
                                    get: { music.consent.appleMusicOn && music.consent.appleMusicSystem == .granted },
                                    set: { on in
                                        if on, music.consent.appleMusicSystem != .granted { asking = .music }
                                        else { Task { await music.setAppleMusic(on) } }
                                    }),
                                identifier: "music.appleMusic") {
                    Toggle("Inly SI can play, pause, skip and queue", isOn: binding(\.siControlsMusic))
                        .tint(HubTheme.mark)
                        .disabled(!music.consent.canReadMusic)
                    Toggle("Calm breathing follows the music", isOn: binding(\.calmFollowsMusic))
                        .tint(HubTheme.mark)
                        .disabled(!music.consent.canReadMusic)
                    note(String(localized: "Inly reads the song that's playing, your recent plays and your library on this iPhone. Apple Music keeps the audio itself locked, so Inly only sees song info like genre and length. Playlists are only saved after you say yes, and every action has Undo."))
                }
                systemLine(music.consent.appleMusicSystem, name: String(localized: "Apple Music"))
            }

            Section {
                CalmConsentCard(symbol: "waveform", title: String(localized: "Room mic"), line: String(localized: "Hears music in the room. Never records."),
                                isOn: Binding(
                                    get: { music.consent.micOn && music.consent.micSystem == .granted },
                                    set: { on in
                                        if on, music.consent.micSystem != .granted { asking = .mic }
                                        else { Task { await music.setMic(on) } }
                                    }),
                                identifier: "music.mic") {
                    if MusicMic.localCatalog() != nil {
                        Toggle("Recognize bundled songs (on this iPhone)", isOn: binding(\.recognizeSongs))
                            .tint(HubTheme.mark)
                            .disabled(!music.consent.canListen)
                    }
                    note(String(localized: "Only while the sky or Calm is open. The mic hears music playing out loud and turns the bass into light on this iPhone. Audio is never recorded or saved. It works through speakers, not headphones."))
                }
                if case .headphones = music.mic.state {
                    note(String(localized: "Headphones are connected, so the mic can't hear the music. Play it through the speaker."))
                } else if case .unavailable(let why) = music.mic.state {
                    note(why)
                }
                systemLine(music.consent.micSystem, name: String(localized: "Microphone"))
            }

            Section {
                CalmConsentCard(symbol: "shazam.logo", title: String(localized: "Name songs"), line: String(localized: "Sends a fingerprint to Apple."), leavesPhone: true,
                                isOn: Binding(
                                    get: { music.consent.recognizeWorldwide },
                                    set: { on in
                                        if on { asking = .worldwide } else { music.set(\.recognizeWorldwide, false) }
                                    }),
                                disabled: !music.consent.canListen,
                                identifier: "music.shazam") {
                    note(String(localized: "Shazam makes a short fingerprint of the song on this iPhone and sends only that fingerprint to Apple to name it. No audio is sent or saved. Everything else in Mic mode stays on this iPhone."))
                }
            }

            Section {
                CalmConsentCard(symbol: "cloud.sun", title: String(localized: "Sky follows the song"), line: String(localized: "The weather leans toward the song."),
                                isOn: binding(\.bloodbookReacts),
                                disabled: !music.consent.canReadMusic && !music.consent.canListen,
                                identifier: "music.sky") {
                    note(String(localized: "The weather leans toward the song's mood. With Mic mode, rain swells with the bass and strong hits bring lightning, never more than once every 4 seconds. Reduce flashing, Dim Flashing Lights and Reduce Motion keep lightning soft and slow. With everything off, the sky plays on its own. A kept sky (Stay) is saved only on this iPhone."))
                    Button("Clear kept sky", role: .destructive) { confirmClearSky = true }
                        .disabled(!BBSIStore.standard.hasStay)
                }
                Toggle(isOn: $reduceFlashing) {
                    Label("Reduce flashing", systemImage: "bolt.slash")
                }
                .tint(HubTheme.mark)
                .accessibilityIdentifier("music.reduceFlashing")
            }
            .listRowBackground(InlySettingsView.card)
        }
    }
}
#endif

/// Explains the iOS prompt before it appears, so the Allow sheet is never a surprise.
struct MusicAskSheet: View {
    enum Kind { case music, mic, worldwide }
    var kind: Kind
    var onDone: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: kind == .music ? "music.note" : (kind == .mic ? "waveform" : "shazam.logo"))
                .font(.inlyText(26, weight: .regular, admin: .system(size: 26, weight: .regular)))
                .foregroundStyle(HubTheme.caret)
                .frame(width: 52, height: 52)
                .hubGlass(.card, in: Circle())
            Text(kind == .music ? "Let Inly see your music?" : (kind == .mic ? "Let Inly hear the room?" : "Name songs with Shazam?"))
                .font(.inly(21, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(kind == .music
                 ? "Inly reads what's playing, your recent plays and your library, on this iPhone. It never hears Apple Music audio and never changes your library without your yes."
                 : kind == .mic
                 ? "While the sky or Calm is open, Inly listens for music playing out loud and turns the bass into light. Nothing is recorded or saved, and nothing leaves this iPhone."
                 : "While Mic mode listens, Shazam turns a few seconds of the music into a fingerprint on this iPhone and sends only that fingerprint to Apple to identify the song. No audio is sent or saved. The sky then follows that song.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button { onDone(true) } label: {
                    Text("Continue")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .hubGlass(.regular, in: Capsule())
                }
                .buttonStyle(HubPressStyle())
                Button { onDone(false) } label: {
                    Text("Not now")
                        .font(.inly(16))
                        .foregroundStyle(HubTheme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(HubPressStyle())
            }
            Text(kind == .worldwide ? "This is the one Music feature that uses the internet. You can turn it off any time." : "iOS will ask next. You can change this any time.")
                .font(.inly(12))
                .foregroundStyle(HubTheme.dim)
                .frame(maxWidth: .infinity)
        }
        .padding(24)
    }
}

struct MusicNowPlayingRow: View {
    var song: SongInfo?
    var mood: MoodReading
    var playing: Bool
    var listening: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [InlyPalette.deep, Color.black], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: song == nil ? "music.note" : (song?.source == .shazam ? "shazam.logo" : "music.note"))
                    .font(.inlyText(18, weight: .regular, admin: .system(size: 18)))
                    .foregroundStyle(HubTheme.caret)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(song?.title ?? "Nothing playing")
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(1)
                Text(song.map { $0.artist.isEmpty ? "" : $0.artist } ?? "Play something in Apple Music")
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if song != nil {
                Text(mood.title)
                    .font(.inly(12, weight: .medium))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.fg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(InlyPalette.mark.opacity(0.22 + 0.4 * mood.energy)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(song.map { "Now playing \($0.title) by \($0.artist), mood \(mood.title)" } ?? "Nothing playing")
    }
}

// MARK: - Chat cards

struct MusicChatCards: View {
    var session: CompanionSession
    @State private var music = InlyMusic.shared
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(spacing: 8) {
            if let action = music.pendingConfirm, case .savePlaylist(let name, let ids) = action {
                card {
                    Text("Save this playlist?")
                        .font(.inly(15, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                    Text("\(name) · \(ids.count) songs from your library")
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                    if !music.draft.isEmpty {
                        Text(music.draft.prefix(3).map(\.title).joined(separator: " · ") + (music.draft.count > 3 ? " …" : ""))
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.quiet)
                            .lineLimit(1)
                    }
                    HStack(spacing: 12) {
                        Button("Save to Library") { withAnimation(HubTheme.snappy) { music.confirmPending() } }
                            .buttonStyle(HubPressStyle())
                            .font(.inly(14, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                        Button("Not now") { withAnimation(HubTheme.snappy) { music.cancelPending() } }
                            .buttonStyle(HubPressStyle())
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                    }
                }
            } else if music.offer != .none, let line = MusicPattern.line(for: music.offer) {
                card {
                    Text(line)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        if music.offer == .calm {
                            Button { music.dismissOffer(); session.beginBreathing() } label: { Label("Calm with the music", systemImage: "lungs.fill") }
                                .buttonStyle(HubPressStyle())
                                .font(.inly(14, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                        } else {
                            Button { music.dismissOffer(); session.musicPoem(in: context) } label: { Label("A short poem", systemImage: "text.quote") }
                                .buttonStyle(HubPressStyle())
                                .font(.inly(14, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                        }
                        Button("Not now") { withAnimation(HubTheme.snappy) { music.dismissOffer() } }
                            .buttonStyle(HubPressStyle())
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                    }
                    .symbolRenderingMode(.monochrome)
                }
            }
            if let label = music.undoLabel {
                Button { withAnimation(HubTheme.snappy) { music.undo() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.uturn.backward")
                        Text(label)
                    }
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .hubGlass(.regular, in: Capsule())
                }
                .buttonStyle(HubPressStyle())
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .accessibilityHint("Undoes the last music action")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, (music.pendingConfirm != nil || music.offer != .none || music.undoLabel != nil) ? 8 : 0)
        .animation(HubTheme.ease, value: music.undoLabel)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

// MARK: - Bloodbook overlay

/// A soft bloom over the existing Bloodbook film. The renderer is not touched.
/// Glow is capped by BBPulseSafety; Dim Flashing Lights and Reduce Motion keep it slow and low.
struct MusicPulseOverlay: View {
    @State private var music = InlyMusic.shared

    var body: some View {
        let g = music.bloodbookGlow
        ZStack {
            RadialGradient(
                colors: [Color(red: 1, green: 0.92, blue: 0.88).opacity(0.85), InlyPalette.mark.opacity(0.55), .clear],
                center: UnitPoint(x: 0.5, y: 0.08),
                startRadius: 0,
                endRadius: 520
            )
            .blendMode(.screen)
            LinearGradient(colors: [InlyPalette.deep.opacity(0.6), .clear], startPoint: .bottom, endPoint: .center)
                .blendMode(.screen)
        }
        .opacity(g)
        .animation(g > 0 ? .easeOut(duration: music.glowRise) : .easeIn(duration: music.glowDecay), value: g)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
    }
}

/// Small "now playing" tag shown at the top of Bloodbook when the sky is following a song.
struct MusicSkyTag: View {
    var top: CGFloat = 62
    @State private var music = InlyMusic.shared

    var body: some View {
        if music.consent.bloodbookReacts, let song = music.song {
            HStack(spacing: 7) {
                Image(systemName: song.source == .shazam ? "shazam.logo" : "music.note")
                    .font(.inlyText(11, weight: .medium, admin: .system(size: 11, weight: .medium)))
                Text("\(song.title) · \(music.mood.title)")
                    .lineLimit(1)
            }
            .font(.inly(12, weight: .medium))
            .tracking(0.4)
            .foregroundStyle(Color.white.opacity(0.62))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.28)))
            .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.5))
            .padding(.top, top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityLabel("Sky follows \(song.title), mood \(music.mood.title)")
        }
    }
}
