// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Apple Music in Inly: now playing, recent plays, library, and Inly SI music control.
// Opt-in, on-device. MusicKit gives song info only, never audio. No developer token or web API is used.

import Foundation
import MediaAccessibility
import MusicKit
import SwiftData
import SwiftUI
import UIKit

@MainActor
@Observable
final class InlyMusic {
    static let shared = InlyMusic()

    private static let consentKey = InlySettingsKey.musicConsent.rawValue
    private static let offeredKey = InlySettingsKey.musicOfferedDay.rawValue

    private(set) var consent: MusicConsent
    private(set) var song: SongInfo?
    private(set) var isPlaying = false
    private(set) var mood: MoodReading = .neutral
    private(set) var recent: [SongInfo] = []
    /// 0...1 glow from the last bass hit, decays on its own. Read by Bloodbook and the logo.
    private(set) var glow: Double = 0
    private(set) var glowRise: TimeInterval = 0.06
    private(set) var glowDecay: TimeInterval = 0.45
    private(set) var beat = 0
    /// Strength of the latest bass hit (0...1), read with `beat` by Bloodbook's sky.
    private(set) var lastHit: Double = 0
    private(set) var offer: MusicPattern.Offer = .none
    /// A library write waiting for the user's yes.
    private(set) var pendingConfirm: MusicAction?
    private(set) var draft: [MoodPlaylist.Track] = []
    /// "Undo" chip after any Inly SI music action.
    private(set) var undoLabel: String?
    private(set) var lastNote: String?
    #if DEBUG
    private(set) var demo = false
    #endif

    let mic = MusicMic()
    private var ledger = MusicUndoLedger()
    private var poller: Task<Void, Never>?
    private var decayTask: Task<Void, Never>?
    private var undoTask: Task<Void, Never>?
    private var heldSaves: [Int: (name: String, ids: [MusicItemID])] = [:]
    private var heldQueues: [Int: [MusicItemID]] = [:]

    private init() {
        consent = Self.loadConsent()
        consent.appleMusicSystem = Self.systemMusicStatus()
        consent.micSystem = MusicMic.permission()
    }

    // MARK: Consent

    var reduceFlashing: Bool {
        MADimFlashingLightsEnabled() || UIAccessibility.isReduceMotionEnabled
            || UserDefaults.standard.bool(forKey: BBSIFeedView.reduceFlashingKey)
    }

    /// The existing Bloodbook reads this. Neutral when the user hasn't turned it on.
    var bloodbookNudge: BBMoodNudge {
        guard consent.bloodbookReacts, song != nil else { return .none }
        return BBMoodNudge.from(mood, strength: 0.8)
    }

    var bloodbookGlow: Double { consent.bloodbookReacts && consent.canListen ? glow : 0 }

    var calmPace: Double {
        guard consent.calmFollowsMusic, song != nil, isPlaying else { return 1 }
        return CalmMusicPace.scale(for: mood)
    }

    func setAppleMusic(_ on: Bool) async {
        if on, consent.appleMusicSystem != .granted {
            let status = await MusicTransport.requestAuthorization()
            consent.appleMusicSystem = Self.map(status)
        }
        consent.appleMusicOn = on
        if !on { consent.siControlsMusic = false; consent.calmFollowsMusic = false }
        save()
        refreshLoop()
    }

    func setMic(_ on: Bool) async {
        if on, consent.micSystem != .granted {
            consent.micSystem = await MusicMic.ask()
        }
        consent.micOn = on
        if !on { consent.recognizeSongs = false; consent.recognizeWorldwide = false; mic.stop() }
        save()
    }

    func set(_ key: WritableKeyPath<MusicConsent, Bool>, _ on: Bool) {
        consent[keyPath: key] = on
        save()
    }

    func refreshSystem() {
        #if DEBUG
        if demo { return }
        #endif
        consent.appleMusicSystem = Self.systemMusicStatus()
        consent.micSystem = MusicMic.permission()
        refreshLoop()
    }

    private func save() {
        let flags: [String: Bool] = [
            "music": consent.appleMusicOn, "mic": consent.micOn, "shazam": consent.recognizeSongs, "shazamWorld": consent.recognizeWorldwide,
            "bb": consent.bloodbookReacts, "calm": consent.calmFollowsMusic, "si": consent.siControlsMusic,
        ]
        InlyProtectedPrefs.setData(try? JSONEncoder().encode(flags), forKey: Self.consentKey)
    }

    private static func loadConsent() -> MusicConsent {
        var c = MusicConsent.off
        guard let data = InlyProtectedPrefs.data(forKey: consentKey),
              let flags = try? JSONDecoder().decode([String: Bool].self, from: data) else { return c }
        c.appleMusicOn = flags["music"] ?? false
        c.micOn = flags["mic"] ?? false
        c.recognizeSongs = flags["shazam"] ?? false
        c.recognizeWorldwide = flags["shazamWorld"] ?? false
        c.bloodbookReacts = flags["bb"] ?? false
        c.calmFollowsMusic = flags["calm"] ?? false
        c.siControlsMusic = flags["si"] ?? false
        return c
    }

    private static func systemMusicStatus() -> MusicConsent.System { map(MusicAuthorization.currentStatus) }

    private static func map(_ s: MusicAuthorization.Status) -> MusicConsent.System {
        switch s {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        default: return .notAsked
        }
    }

    /// Settings › Delete all data clears these too.
    func forget() {
        mic.stop()
        InlyProtectedPrefs.remove(Self.consentKey)
        InlyProtectedPrefs.remove(Self.offeredKey)
        consent = .off
        consent.appleMusicSystem = Self.systemMusicStatus()
        consent.micSystem = MusicMic.permission()
        song = nil; recent = []; draft = []; mood = .neutral
        // Bloodbook's kept sky (Stay) is on-device data too.
        BBSIStore.standard.clear()
        refreshLoop()
    }

    // MARK: Now playing

    func refreshLoop() {
        poller?.cancel()
        #if DEBUG
        if demo { return }
        #endif
        guard consent.canReadMusic else {
            song = nil
            isPlaying = false
            mood = .neutral
            return
        }
        poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if UIApplication.shared.applicationState == .active { self.readNowPlaying() }
                try? await Task.sleep(for: .seconds(4))
            }
        }
        Task { await loadRecent() }
    }

    private func readNowPlaying() {
        let player = SystemMusicPlayer.shared
        isPlaying = player.state.playbackStatus == .playing
        guard let entry = player.queue.currentEntry else {
            if song?.source != .shazam { song = nil; mood = .neutral }
            return
        }
        var next = SongInfo(title: entry.title, artist: entry.subtitle ?? "", position: player.playbackTime)
        if case .song(let s)? = entry.item {
            next.genres = s.genreNames
            next.duration = s.duration ?? 0
            next.artist = s.artistName
        }
        if next.title != song?.title || next.artist != song?.artist {
            if let current = song, current.source == .appleMusic { remember(current) }
        }
        song = next
        mood = MusicMood.read(next)
    }

    private func remember(_ s: SongInfo) {
        recent.insert(s, at: 0)
        if recent.count > 25 { recent.removeLast(recent.count - 25) }
        checkPattern()
    }

    func loadRecent() async {
        guard consent.canReadMusic else { return }
        var request = MusicLibraryRequest<Song>()
        request.sort(by: \.lastPlayedDate, ascending: false)
        request.limit = 25
        InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
        guard let response = try? await request.response() else { return }
        recent = response.items.map { SongInfo(title: $0.title, artist: $0.artistName, genres: $0.genreNames, duration: $0.duration ?? 0) }
        checkPattern()
    }

    private func checkPattern() {
        let today = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        let offered = (InlyProtectedPrefs.string(forKey: Self.offeredKey)).flatMap(Double.init) == today
        offer = MusicPattern.offer(recent: recent.map(MusicMood.read), hour: Calendar.current.component(.hour, from: .now), offeredToday: offered)
    }

    func dismissOffer() {
        offer = .none
        let today = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        InlyProtectedPrefs.setString(String(today), forKey: Self.offeredKey)
    }

    // MARK: Mic mode

    func startListening() {
        guard consent.canListen else { return }
        let dim = reduceFlashing
        mic.start(recognize: consent.canRecognize, worldwide: consent.canRecognizeWorldwide, reduceFlashing: dim, onHit: { [weak self] strength, _ in
            self?.hit(strength)
        }, onSong: { [weak self] found in
            guard let self, let found else { return }
            // A song the user can see in Apple Music wins; Shazam fills in when nothing is playing here.
            if self.song == nil || self.song?.source != .appleMusic {
                self.song = found
                self.mood = MusicMood.read(found)
            }
        })
    }

    func stopListening() {
        mic.stop()
        glow = 0
    }

    private func hit(_ strength: Double) {
        let dim = reduceFlashing
        glowRise = BBPulseSafety.rise(reduceFlashing: dim)
        glowDecay = BBPulseSafety.decay(reduceFlashing: dim)
        glow = BBPulseSafety.glow(for: strength, reduceFlashing: dim)
        lastHit = strength
        beat &+= 1
        decayTask?.cancel()
        decayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.glowRise ?? 0.06))
            guard !Task.isCancelled else { return }
            self?.glow = 0
        }
    }

    // MARK: Inly SI control

    /// Handles a music request from the user's own message. Nil when the message isn't about music.
    func reply(to message: String) -> String? {
        guard let action = MusicGate.intent(from: message) else { return nil }
        switch InlyShield.music(action, consent: consent) {
        case .deny(let why):
            return "\(why) You can turn it on in Settings › Music. Nothing was changed."
        case .confirm:
            pendingConfirm = action
            return "Ready to \(action.summary.lowercased()). I'll only save it if you say yes."
        case .allow:
            return run(action)
        }
    }

    private func run(_ action: MusicAction) -> String {
        let now = Date().timeIntervalSince1970
        switch action {
        case .play, .pause, .skip, .previous:
            Task.detached { await MusicTransport.perform(action) }
        case .queue(let names):
            let entry = ledger.record(action, at: now)
            Task { await self.holdQueue(entry.id, names: names) }
            showUndo("Queued · Undo")
            return names.count == 1 ? "Queued \(names[0]) next. Undo within 8 seconds if that's wrong." : "Queued \(names.count) songs. Undo within 8 seconds if that's wrong."
        case .moodPlaylist(let label, let name):
            Task { await self.buildDraft(label, name: name) }
            return "Building a \(label.rawValue) playlist from your library on this iPhone. Nothing is saved until you say yes."
        case .savePlaylist:
            // Never runs without confirm(); see confirmPending().
            return "That needs your yes first."
        }
        ledger.record(action, at: now)
        showUndo("\(action.summary) · Undo")
        return "\(action.summary)."
    }

    private func buildDraft(_ label: MoodReading.Label, name: String) async {
        var request = MusicLibraryRequest<Song>()
        request.limit = 400
        InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
        guard let response = try? await request.response() else {
            lastNote = "I couldn't read your library."
            return
        }
        let tracks = response.items.map { MoodPlaylist.Track(id: $0.id.rawValue, title: $0.title, artist: $0.artistName, genres: $0.genreNames) }
        draft = MoodPlaylist.draft(for: label, from: tracks)
        guard !draft.isEmpty else {
            lastNote = "I didn't find \(label.rawValue) songs in your library."
            return
        }
        pendingConfirm = .savePlaylist(name: name, songs: draft.map(\.id))
    }

    /// The user tapped Save. The write waits out the undo window first.
    func confirmPending() {
        guard let action = pendingConfirm, case .savePlaylist(let name, let ids) = action,
              InlyShield.music(action, consent: consent) == .confirm else { pendingConfirm = nil; return }
        pendingConfirm = nil
        let entry = ledger.record(action, at: Date().timeIntervalSince1970)
        heldSaves[entry.id] = (name, ids.map { MusicItemID($0) })
        showUndo("Saving \"\(name)\" · Undo")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(MusicUndoLedger.window + 0.3))
            await self.flushHeld()
        }
    }

    func cancelPending() {
        pendingConfirm = nil
        draft = []
    }

    func undo() {
        guard let (entry, inverse) = ledger.undoLast(at: Date().timeIntervalSince1970) else { undoLabel = nil; return }
        heldSaves[entry.id] = nil
        heldQueues[entry.id] = nil
        if let inverse { _ = runSilently(inverse) }
        undoLabel = nil
        lastNote = "Undone."
    }

    private func runSilently(_ action: MusicAction) -> Bool {
        switch action {
        case .play, .pause, .skip, .previous:
            Task.detached { await MusicTransport.perform(action) }
            return true
        default:
            return false
        }
    }

    private func holdQueue(_ id: Int, names: [String]) async {
        var ids: [MusicItemID] = []
        for name in names {
            var request = MusicLibraryRequest<Song>()
            request.filter(matching: \.title, contains: name)
            request.limit = 1
            InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
            if let s = try? await request.response().items.first { ids.append(s.id) }
        }
        heldQueues[id] = ids
        try? await Task.sleep(for: .seconds(MusicUndoLedger.window + 0.3))
        await flushHeld()
    }

    private func flushHeld() async {
        let due = ledger.due(at: Date().timeIntervalSince1970)
        for entry in due {
            if let save = heldSaves.removeValue(forKey: entry.id) {
                var request = MusicLibraryRequest<Song>()
                request.filter(matching: \.id, memberOf: save.ids)
                InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
                let songs = (try? await request.response().items) ?? []
                do {
                    _ = try await MusicLibrary.shared.createPlaylist(name: save.name, description: "Made with Inly on this iPhone.", items: songs)
                    lastNote = "Saved \"\(save.name)\" to your library."
                } catch {
                    lastNote = "Apple Music didn't save the playlist. Nothing changed."
                }
                draft = []
            }
            if let ids = heldQueues.removeValue(forKey: entry.id), !ids.isEmpty {
                var request = MusicLibraryRequest<Song>()
                request.filter(matching: \.id, memberOf: ids)
                InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
                let songs = (try? await request.response().items).map { Array($0) } ?? []
                if !songs.isEmpty {
                    await MusicTransport.queueNext(songs)
                }
            }
        }
    }

    private func showUndo(_ label: String) {
        undoLabel = label
        undoTask?.cancel()
        undoTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(MusicUndoLedger.window))
            guard !Task.isCancelled else { return }
            withAnimation(HubTheme.ease) { self?.undoLabel = nil }
        }
    }

    // MARK: Demo (simulator screenshots only)

    #if DEBUG
    func startDemo() {
        demo = true
        consent.appleMusicOn = true
        consent.appleMusicSystem = .granted
        consent.micOn = true
        consent.micSystem = .granted
        consent.recognizeSongs = true
        consent.recognizeWorldwide = true
        consent.bloodbookReacts = true
        consent.calmFollowsMusic = true
        consent.siControlsMusic = true
        song = SongInfo(title: "Night Drive (demo)", artist: "Inly", genres: ["Electronic"], duration: 214, position: 96, source: .demo)
        isPlaying = true
        mood = MusicMood.read(song)
        recent = [
            SongInfo(title: "Low Tide", artist: "Demo", genres: ["Alternative"]),
            SongInfo(title: "Glass", artist: "Demo", genres: ["Ambient"]),
            SongInfo(title: "Red Line", artist: "Demo", genres: ["Hip-Hop/Rap"]),
        ]
        Task { @MainActor [weak self] in
            var n = 0
            while let self, self.demo {
                try? await Task.sleep(for: .milliseconds(500))
                n += 1
                self.hit(n % 4 == 0 ? 1 : 0.55)
            }
        }
    }

    func demoConfirm() {
        draft = [
            MoodPlaylist.Track(id: "d1", title: "Glass", artist: "Demo", genres: ["Ambient"]),
            MoodPlaylist.Track(id: "d2", title: "Slow Bloom", artist: "Demo", genres: ["Piano"]),
            MoodPlaylist.Track(id: "d3", title: "Harbor", artist: "Demo", genres: ["New Age"]),
        ]
        pendingConfirm = .savePlaylist(name: "Inly · Calm", songs: draft.map(\.id))
    }

    func demoOffer() { offer = .calm }

    func demoUndo() { showUndo("Queued · Undo") }
    #endif
}

/// MusicKit player calls run off the main actor on purpose. The app defaults to MainActor isolation, and
/// a MainActor-isolated closure called by a framework on another thread traps at runtime (the
/// MetricKit launch crash, 16 Nov). Everything here is nonisolated; results hop back with @MainActor.
nonisolated enum MusicTransport {
    static func perform(_ action: MusicAction) async {
        if action == .play || action == .skip || action == .previous {
            InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
        }
        let player = SystemMusicPlayer.shared
        switch action {
        case .play: try? await player.play()
        case .pause: player.pause()
        case .skip: try? await player.skipToNextEntry()
        case .previous: try? await player.skipToPreviousEntry()
        default: break
        }
    }

    static func queueNext(_ songs: [Song]) async {
        InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
        try? await SystemMusicPlayer.shared.queue.insert(MusicItemCollection(songs), position: .afterCurrentEntry)
    }

    static func requestAuthorization() async -> MusicAuthorization.Status {
        InlyOutboundLog.record(capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true)
        return await MusicAuthorization.request()
    }
}

extension CompanionSession {
    /// A short poem for the music pattern offer. Uses the on-device poem bank.
    func musicPoem(in context: ModelContext) {
        let chat = currentOrNew(startingWith: "A poem for tonight", in: context)
        let seed = MoodPoem.stamp("music|\(Date().timeIntervalSinceReferenceDate)|\(UUID().uuidString)")
        let poem = MoodPoem.compose(seed: seed, avoiding: MoodPoemLog.recent())
        MoodPoemLog.remember(poem)
        context.insert(ChatMessage(role: .inly, text: MoodPoem.attach(to: "For the songs you've had on tonight.", poem: poem), session: chat.id))
        chat.lastAt = .now
        try? context.save()
        onReply?()
    }
}
