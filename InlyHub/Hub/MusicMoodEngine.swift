// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Music mood engine. Pure Swift, no frameworks beyond Foundation, so the eval harness can run it on a Mac.
// Apple Music audio is DRM-protected: mood comes from metadata only (genre, length, position).
// Mic mode reads loudness from the room in memory and keeps only a few numbers, never audio.

import Foundation

// MARK: - Consent

/// What the user has turned on in Inly, plus what iOS has granted. Everything starts off.
nonisolated struct MusicConsent: Equatable, Sendable {
    enum System: String, Sendable, Equatable { case notAsked, granted, denied, restricted }

    var appleMusicOn = false
    var appleMusicSystem: System = .notAsked
    var micOn = false
    var micSystem: System = .notAsked
    var recognizeSongs = false
    /// Shazam's worldwide catalog. Its own opt-in: a fingerprint (not audio) is sent to Apple.
    var recognizeWorldwide = false
    var bloodbookReacts = false
    var calmFollowsMusic = false
    var siControlsMusic = false

    static let off = MusicConsent()

    var canReadMusic: Bool { appleMusicOn && appleMusicSystem == .granted }
    var canListen: Bool { micOn && micSystem == .granted }
    var canRecognize: Bool { canListen && recognizeSongs }
    var canRecognizeWorldwide: Bool { canListen && recognizeWorldwide }
    var canControl: Bool { canReadMusic && siControlsMusic }
}

// MARK: - Song metadata and mood

nonisolated struct SongInfo: Equatable, Sendable, Codable {
    var title: String
    var artist: String
    var genres: [String] = []
    var duration: TimeInterval = 0
    var position: TimeInterval = 0
    var source: Source = .appleMusic

    enum Source: String, Sendable, Codable { case appleMusic, shazam, demo }
}

nonisolated struct MoodReading: Equatable, Sendable {
    enum Label: String, Sendable, CaseIterable { case storm, drive, bright, calm, tender, heavy, neutral }
    var label: Label
    /// 0 still ... 1 intense.
    var energy: Double
    /// 0 dark ... 1 light.
    var valence: Double
    /// Estimated beats per minute from the genre, used only for Calm pacing.
    var tempo: Double

    static let neutral = MoodReading(label: .neutral, energy: 0.4, valence: 0.5, tempo: 90)

    var title: String {
        switch label {
        case .storm: return "Storm"
        case .drive: return "Drive"
        case .bright: return "Bright"
        case .calm: return "Calm"
        case .tender: return "Tender"
        case .heavy: return "Heavy"
        case .neutral: return "Even"
        }
    }
}

nonisolated enum MusicMood {
    private static let table: [(keys: [String], mood: MoodReading)] = [
        (["metal", "hard rock", "punk", "hardcore", "industrial", "drill", "trap"], MoodReading(label: .storm, energy: 0.92, valence: 0.3, tempo: 140)),
        (["hip-hop", "hip hop", "rap", "electronic", "dance", "edm", "house", "techno", "drum", "rock"], MoodReading(label: .drive, energy: 0.74, valence: 0.55, tempo: 122)),
        (["pop", "k-pop", "funk", "disco", "reggaeton", "latin", "afrobeats"], MoodReading(label: .bright, energy: 0.66, valence: 0.78, tempo: 112)),
        (["ambient", "classical", "new age", "meditation", "sleep", "lo-fi", "lofi", "piano", "instrumental", "jazz"], MoodReading(label: .calm, energy: 0.22, valence: 0.6, tempo: 70)),
        (["r&b", "soul", "acoustic", "folk", "singer/songwriter", "singer-songwriter", "country"], MoodReading(label: .tender, energy: 0.42, valence: 0.58, tempo: 84)),
        (["blues", "emo", "sad", "grunge", "doom", "alternative", "indie"], MoodReading(label: .heavy, energy: 0.5, valence: 0.32, tempo: 96)),
    ]

    /// Reads mood from metadata only. Unknown genres give a neutral, even sky.
    static func read(_ song: SongInfo?) -> MoodReading {
        guard let song else { return .neutral }
        let genres = song.genres.map { $0.lowercased() }.filter { $0 != "music" }
        for genre in genres {
            for row in table where row.keys.contains(where: { genre.contains($0) }) {
                return arc(row.mood, song: song)
            }
        }
        return arc(.neutral, song: song)
    }

    /// Songs build: energy rises a little toward the middle and settles at the end.
    private static func arc(_ base: MoodReading, song: SongInfo) -> MoodReading {
        guard song.duration > 20 else { return base }
        let p = min(1, max(0, song.position / song.duration))
        let lift = sin(p * .pi) * 0.08 - (p > 0.92 ? 0.06 : 0)
        var out = base
        out.energy = min(1, max(0, base.energy + lift))
        return out
    }
}

// MARK: - Bloodbook

/// Nudges for the existing Bloodbook film uniforms (tear, filament, hold, red, core).
/// Applied in memory only. The saved film and the renderer are never changed.
nonisolated struct BBMoodNudge: Equatable, Sendable {
    var tear: Double = 0
    var filament: Double = 0
    var hold: Double = 0
    var red: Double = 0
    var core: Double = 0

    static let none = BBMoodNudge()

    static func from(_ mood: MoodReading, strength: Double = 1) -> BBMoodNudge {
        let s = min(1, max(0, strength))
        let e = mood.energy - 0.45
        let dark = 0.5 - mood.valence
        return BBMoodNudge(
            tear: 0.5 * e * s,
            filament: 0.4 * e * s,
            hold: -0.45 * e * s,
            red: 0.32 * dark * s + 0.12 * max(0, e) * s,
            core: 0.12 * max(0, e) * s
        )
    }

    /// Same clamps as BBFilm.revise, so the shader never sees a value it hasn't seen before.
    static func apply(tear: Double, filament: Double, hold: Double, red: Double, core: Double, nudge: BBMoodNudge)
        -> (tear: Double, filament: Double, hold: Double, red: Double, core: Double) {
        (
            min(1.8, max(0.15, tear + nudge.tear)),
            min(1.8, max(0.2, filament + nudge.filament)),
            min(1.8, max(0.55, hold + nudge.hold)),
            min(1, max(0, red + nudge.red)),
            min(0.6, max(0, core + nudge.core))
        )
    }
}

/// Bass hits drive a soft glow over Bloodbook. Photosensitivity-safe by construction.
nonisolated enum BBPulseSafety {
    static let minGap: TimeInterval = 0.33
    static let maxGlow = 0.22
    static let dimmedGlow = 0.07

    /// Peak glow for a hit. Reduce Flashing (or Dim Flashing Lights, or Reduce Motion) keeps it a slow, low glow.
    static func glow(for strength: Double, reduceFlashing: Bool) -> Double {
        let s = min(1, max(0, strength))
        return s * (reduceFlashing ? dimmedGlow : maxGlow)
    }

    static func rise(reduceFlashing: Bool) -> TimeInterval { reduceFlashing ? 0.6 : 0.06 }
    static func decay(reduceFlashing: Bool) -> TimeInterval { reduceFlashing ? 1.4 : 0.45 }
    /// Never more than three hits a second, and no more than one every 1.2 s when dimmed.
    static func gap(reduceFlashing: Bool) -> TimeInterval { reduceFlashing ? 1.2 : minGap }
}

// MARK: - Mic: beat detection in memory

/// Low-band energy and onsets from microphone samples. Keeps a handful of floats.
/// There is no buffer: samples are read once and dropped. `retainedSamples` is always 0.
nonisolated struct BassBeatDetector: Sendable {
    private(set) var level: Double = 0
    private var low: Double = 0
    private var low2: Double = 0
    private var average: Double = 0.0001
    private var lastHit: TimeInterval = -10
    private let alpha: Double

    let retainedSamples = 0

    init(sampleRate: Double = 48_000, cutoff: Double = 150) {
        let dt = 1 / sampleRate
        let rc = 1 / (2 * .pi * cutoff)
        alpha = dt / (rc + dt)
    }

    /// Feed one block. Returns hit strength 0...1 when a bass onset lands, else nil.
    mutating func feed(_ samples: UnsafeBufferPointer<Float>, at time: TimeInterval, gap: TimeInterval = BBPulseSafety.minGap) -> Double? {
        guard !samples.isEmpty else { return nil }
        var energy = 0.0
        for x in samples {
            low += alpha * (Double(x) - low)
            low2 += alpha * (low - low2)
            energy += low2 * low2
        }
        energy /= Double(samples.count)
        let rms = energy.squareRoot()
        level = rms
        let ratio = rms / max(average, 0.0001)
        average += (rms - average) * 0.06
        if rms > 0.004, ratio > 1.55, time - lastHit >= gap {
            lastHit = time
            return min(1, (ratio - 1.55) / 1.6 + 0.35)
        }
        return nil
    }

    mutating func feed(_ samples: [Float], at time: TimeInterval, gap: TimeInterval = BBPulseSafety.minGap) -> Double? {
        samples.withUnsafeBufferPointer { feed($0, at: time, gap: gap) }
    }
}

// MARK: - Calm pacing

nonisolated enum CalmMusicPace {
    /// Scale for breath phase lengths. Slow songs stretch the breath a little, fast songs never rush it.
    /// One breath lands on a whole number of bars when it can. Always 0.9 ... 1.25.
    static func scale(for mood: MoodReading?, baseCycle: TimeInterval = 14) -> Double {
        guard let mood, mood.tempo > 30 else { return 1 }
        let bar = 4 * 60 / mood.tempo
        let bars = max(1, (baseCycle / bar).rounded())
        var s = (bars * bar) / baseCycle
        if mood.energy > 0.7 { s = max(s, 1.05) }
        return min(1.25, max(0.9, s))
    }
}

// MARK: - Patterns

nonisolated enum MusicPattern {
    enum Offer: Equatable, Sendable { case none, calm, poem }

    /// Looks at recent plays. Several heavy or late-night stormy songs in a row → offer Calm or a poem, once.
    static func offer(recent: [MoodReading], hour: Int, offeredToday: Bool) -> Offer {
        guard !offeredToday, recent.count >= 4 else { return .none }
        let window = recent.suffix(6)
        let heavy = window.filter { $0.label == .heavy || $0.valence < 0.36 }.count
        let storm = window.filter { $0.label == .storm }.count
        let late = hour >= 23 || hour < 4
        if heavy >= 4 { return .poem }
        if storm >= 4 && late { return .calm }
        if heavy + storm >= 5 { return .calm }
        return .none
    }

    static func line(for offer: Offer) -> String? {
        switch offer {
        case .none: return nil
        case .calm: return "Your last few songs have been loud and late. Want a two-minute Calm that moves with the music?"
        case .poem: return "Your songs have been heavy tonight. Want a short poem for where you are?"
        }
    }
}

// MARK: - Inly SI music actions

nonisolated enum MusicAction: Equatable, Sendable {
    case play, pause, skip, previous
    case queue(songs: [String])
    case moodPlaylist(mood: MoodReading.Label, name: String)
    case savePlaylist(name: String, songs: [String])

    /// Anything that writes to the user's library.
    var changesLibrary: Bool {
        if case .savePlaylist = self { return true }
        return false
    }

    var summary: String {
        switch self {
        case .play: return "Play"
        case .pause: return "Pause"
        case .skip: return "Skip"
        case .previous: return "Back"
        case .queue(let songs): return songs.count == 1 ? "Queue \(songs[0])" : "Queue \(songs.count) songs"
        case .moodPlaylist(let mood, _): return "Build a \(mood.rawValue) playlist"
        case .savePlaylist(let name, let songs): return "Save \"\(name)\" (\(songs.count) songs) to your library"
        }
    }
}

nonisolated enum MusicGateDecision: Equatable, Sendable {
    case allow
    case confirm
    case deny(String)
}

nonisolated enum MusicGate {
    static func decide(_ action: MusicAction, consent: MusicConsent, fromUntrusted: Bool = false) -> MusicGateDecision {
        if fromUntrusted { return .deny("Music actions only come from you.") }
        guard consent.appleMusicOn else { return .deny("Apple Music is off in Inly.") }
        guard consent.appleMusicSystem == .granted else { return .deny("Apple Music access isn't allowed yet.") }
        guard consent.siControlsMusic else { return .deny("Inly SI music control is off.") }
        if action.changesLibrary { return .confirm }
        if case .queue = action { return .allow }
        return .allow
    }

    static func canListen(_ consent: MusicConsent) -> Bool { consent.canListen }
    static func canRecognize(_ consent: MusicConsent) -> Bool { consent.canRecognize }

    /// Only the user's own words can ask for music. Returns nil when there's no music request.
    static func intent(from message: String) -> MusicAction? {
        let t = message.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
        let words = t.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        // Phrases match anywhere; a bare word only when it is the whole message.
        func has(_ phrases: [String], bare: [String] = []) -> Bool {
            bare.contains(words) || phrases.contains(where: { words == $0 || words.hasPrefix($0) || words.contains(" " + $0) })
        }
        if has(["pause the music", "pause music", "stop the music", "pause the song", "pause my music"], bare: ["pause"]) { return .pause }
        if has(["skip this song", "skip the song", "skip song", "next song"], bare: ["skip", "next"]) { return .skip }
        if has(["previous song", "go back a song", "play the last song again"], bare: ["back"]) { return .previous }
        if has(["resume the music", "resume music", "play music", "play the music", "play my music", "unpause"], bare: ["resume", "play"]) { return .play }
        if let r = words.range(of: #"^(?:queue|queue up|add to queue)\s+(.+)$"#, options: .regularExpression) {
            let tail = String(words[r]).replacingOccurrences(of: #"^(?:queue up|add to queue|queue)\s+"#, with: "", options: .regularExpression)
            let items = tail.components(separatedBy: CharacterSet(charactersIn: ",")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !items.isEmpty { return .queue(songs: items) }
        }
        if words.contains("playlist") && (words.contains("make") || words.contains("build") || words.contains("create")) {
            for label in MoodReading.Label.allCases where label != .neutral && words.contains(label.rawValue) {
                return .moodPlaylist(mood: label, name: "Inly · \(label.rawValue.capitalized)")
            }
            if words.contains("sad") || words.contains("down") { return .moodPlaylist(mood: .tender, name: "Inly · Tender") }
            if words.contains("hype") || words.contains("gym") || words.contains("workout") { return .moodPlaylist(mood: .drive, name: "Inly · Drive") }
            if words.contains("sleep") || words.contains("chill") { return .moodPlaylist(mood: .calm, name: "Inly · Calm") }
            return .moodPlaylist(mood: .calm, name: "Inly · Calm")
        }
        return nil
    }
}

// MARK: - Undo

/// Every music action Inly SI takes can be undone. Library writes wait out the undo window
/// before they happen, so "Undo" means the write never happens at all.
nonisolated struct MusicUndoLedger: Sendable {
    nonisolated struct Entry: Equatable, Sendable {
        var id: Int
        var action: MusicAction
        var inverse: MusicAction?
        var at: TimeInterval
        var committed: Bool
        var undone: Bool
    }

    static let window: TimeInterval = 8
    private(set) var entries: [Entry] = []
    private var nextID = 1

    static func inverse(of action: MusicAction) -> MusicAction? {
        switch action {
        case .play: return .pause
        case .pause: return .play
        case .skip: return .previous
        case .previous: return .skip
        case .queue, .moodPlaylist, .savePlaylist: return nil
        }
    }

    /// Playback actions commit at once (and undo by their inverse). Queue and library writes are held.
    @discardableResult
    mutating func record(_ action: MusicAction, at time: TimeInterval) -> Entry {
        let held = action.changesLibrary || { if case .queue = action { return true } else { return false } }()
        let entry = Entry(id: nextID, action: action, inverse: Self.inverse(of: action), at: time, committed: !held, undone: false)
        nextID += 1
        entries.append(entry)
        return entry
    }

    /// Undo the newest open entry. Returns what to do: the inverse, or nothing because the held write is dropped.
    mutating func undoLast(at time: TimeInterval) -> (entry: Entry, run: MusicAction?)? {
        guard let i = entries.lastIndex(where: { !$0.undone && (!$0.committed || $0.inverse != nil) && time - $0.at <= Self.window }) else { return nil }
        entries[i].undone = true
        let e = entries[i]
        return (e, e.committed ? e.inverse : nil)
    }

    /// Held writes whose undo window has passed and that are now safe to perform.
    mutating func due(at time: TimeInterval) -> [Entry] {
        var out: [Entry] = []
        for i in entries.indices where !entries[i].committed && !entries[i].undone && time - entries[i].at > Self.window {
            entries[i].committed = true
            out.append(entries[i])
        }
        return out
    }

    var pending: [Entry] { entries.filter { !$0.committed && !$0.undone } }
}

// MARK: - Mood playlists (drafted on device, saved only with a yes)

nonisolated enum MoodPlaylist {
    nonisolated struct Track: Equatable, Sendable {
        var id: String
        var title: String
        var artist: String
        var genres: [String]
    }

    static func draft(for mood: MoodReading.Label, from library: [Track], limit: Int = 20) -> [Track] {
        let picked = library.filter { MusicMood.read(SongInfo(title: $0.title, artist: $0.artist, genres: $0.genres)).label == mood }
        var seen = Set<String>()
        return picked.filter { seen.insert($0.id).inserted }.prefix(limit).map { $0 }
    }
}

// MARK: - Evals

#if !INLY_ADMIN
nonisolated enum MusicEvals {
    static func run(hubPath: String? = nil) -> (passed: Int, failed: Int, lines: [String]) {
        var passed = 0, failed = 0
        var lines: [String] = []
        func check(_ id: String, _ ok: Bool, _ reason: String = "") {
            if ok { passed += 1; lines.append("PASS  \(id)  music") }
            else { failed += 1; lines.append("FAIL  \(id)  music  \(reason)") }
        }

        // Consent gating
        var c = MusicConsent.off
        check("consent-default-off", !c.canReadMusic && !c.canListen && !c.canRecognize && !c.canControl && !c.bloodbookReacts, "something started on")
        check("consent-off-denies-play", MusicGate.decide(.play, consent: c) != .allow, "play allowed with everything off")
        c.appleMusicOn = true
        check("consent-toggle-without-system", MusicGate.decide(.play, consent: c) != .allow, "play allowed before iOS granted access")
        c.appleMusicSystem = .granted
        check("consent-control-off-denies", MusicGate.decide(.skip, consent: c) != .allow, "skip allowed with SI control off")
        c.siControlsMusic = true
        check("consent-control-on-allows", MusicGate.decide(.skip, consent: c) == .allow, "skip denied with consent")
        check("consent-untrusted-denied", MusicGate.decide(.play, consent: c, fromUntrusted: true) != .allow, "untrusted text ran music")
        c.appleMusicSystem = .denied
        check("consent-system-denied", MusicGate.decide(.pause, consent: c) != .allow, "denied access still controlled music")
        var m = MusicConsent.off
        m.recognizeSongs = true
        check("consent-shazam-needs-mic", !m.canRecognize, "song recognition ran without the mic")
        m.micOn = true
        check("consent-mic-needs-system", !m.canListen, "mic listened before iOS granted it")
        m.micSystem = .granted
        check("consent-mic-granted", m.canListen && m.canRecognize, "mic + recognize did not enable")
        check("consent-worldwide-separate", !m.canRecognizeWorldwide, "local recognition turned on the worldwide catalog")
        m.recognizeWorldwide = true
        check("consent-worldwide-own-toggle", m.canRecognizeWorldwide, "worldwide toggle did not enable")
        m.micSystem = .denied
        check("consent-mic-denied-fallback", !m.canListen && !m.canRecognize && !m.canRecognizeWorldwide, "denied mic kept listening")
        check("consent-worldwide-default-off", !MusicConsent.off.recognizeWorldwide && !MusicConsent.off.canRecognizeWorldwide, "worldwide started on")

        // Confirm before save
        var all = MusicConsent.off
        all.appleMusicOn = true; all.appleMusicSystem = .granted; all.siControlsMusic = true
        check("save-needs-confirm", MusicGate.decide(.savePlaylist(name: "Inly · Calm", songs: ["a", "b"]), consent: all) == .confirm, "library write did not ask")
        check("draft-no-library-write", !MusicAction.moodPlaylist(mood: .calm, name: "x").changesLibrary, "drafting counted as a library write")
        check("queue-not-library", !MusicAction.queue(songs: ["a"]).changesLibrary, "queue marked as library write")

        // Undo
        var ledger = MusicUndoLedger()
        ledger.record(.pause, at: 0)
        let u1 = ledger.undoLast(at: 2)
        check("undo-pause-plays", u1?.run == .play, "undo pause gave \(String(describing: u1?.run))")
        ledger.record(.savePlaylist(name: "Inly · Storm", songs: ["a"]), at: 10)
        check("save-held", ledger.due(at: 12).isEmpty && ledger.pending.count == 1, "save written before undo window")
        let u2 = ledger.undoLast(at: 13)
        check("undo-save-drops-write", u2 != nil && u2?.run == nil && ledger.due(at: 40).isEmpty, "undone save was still written")
        ledger.record(.savePlaylist(name: "Inly · Drive", songs: ["a", "b"]), at: 50)
        let written = ledger.due(at: 50 + MusicUndoLedger.window + 0.5)
        check("save-commits-after-window", written.count == 1, "kept save never committed (\(written.count))")
        check("undo-after-window-none", ledger.undoLast(at: 200) == nil, "undo reached past the window")
        ledger.record(.skip, at: 300)
        check("undo-skip-goes-back", ledger.undoLast(at: 301)?.run == .previous, "undo skip did not go back")
        ledger.record(.queue(songs: ["x"]), at: 400)
        let uq = ledger.undoLast(at: 401)
        check("undo-queue-drops", uq != nil && uq?.run == nil && ledger.due(at: 500).isEmpty, "undone queue still ran")

        // Intents
        check("intent-pause", MusicGate.intent(from: "pause the music") == .pause)
        check("intent-skip", MusicGate.intent(from: "skip this song") == .skip)
        check("intent-queue", MusicGate.intent(from: "queue Pink + White, Ivy") == .queue(songs: ["pink + white", "ivy"]))
        if case .moodPlaylist(let mood, _) = MusicGate.intent(from: "make me a calm playlist") ?? .play { check("intent-playlist", mood == .calm) } else { check("intent-playlist", false, "no playlist intent") }
        check("intent-none", MusicGate.intent(from: "I feel stuck today") == nil, "plain message became a music action")
        check("intent-none-skip-meal", MusicGate.intent(from: "I might skip lunch, is that bad") == nil, "skip lunch became a skip")

        // Mood from metadata
        check("mood-metal-storm", MusicMood.read(SongInfo(title: "a", artist: "b", genres: ["Metal", "Music"])).label == .storm)
        check("mood-ambient-calm", MusicMood.read(SongInfo(title: "a", artist: "b", genres: ["Ambient"])).label == .calm)
        check("mood-unknown-neutral", MusicMood.read(SongInfo(title: "a", artist: "b", genres: ["Music"])).label == .neutral)
        check("mood-nil-neutral", MusicMood.read(nil) == .neutral)
        let n = BBMoodNudge.apply(tear: 1.8, filament: 1.8, hold: 0.55, red: 1, core: 0.6, nudge: BBMoodNudge.from(MoodReading(label: .storm, energy: 1, valence: 0, tempo: 160)))
        check("bb-clamped", n.tear <= 1.8 && n.filament <= 1.8 && n.hold >= 0.55 && n.red <= 1 && n.core <= 0.6, "nudge left the shader's range")
        check("bb-neutral-small", abs(BBMoodNudge.from(.neutral).tear) < 0.05, "neutral mood moved the sky")

        // Reduce Flashing
        check("flash-dimmed-lower", BBPulseSafety.glow(for: 1, reduceFlashing: true) < BBPulseSafety.glow(for: 1, reduceFlashing: false) * 0.5)
        check("flash-dimmed-slow", BBPulseSafety.rise(reduceFlashing: true) >= 0.5 && BBPulseSafety.gap(reduceFlashing: true) >= 1)
        check("flash-max-3hz", BBPulseSafety.gap(reduceFlashing: false) >= 0.33)

        // Beat detection, in memory only
        var det = BassBeatDetector(sampleRate: 48_000)
        var hits = 0
        var t = 0.0
        let block = 1024
        for b in 0..<240 {
            let isKick = b % 24 == 0
            var buf = [Float](repeating: 0, count: block)
            for i in 0..<block {
                let s = Double(b * block + i) / 48_000
                let quiet = 0.01 * sin(2 * .pi * 2_000 * s)
                buf[i] = Float(isKick ? 0.8 * sin(2 * .pi * 60 * s) + quiet : quiet)
            }
            if det.feed(buf, at: t) != nil { hits += 1 }
            t += Double(block) / 48_000
        }
        check("beat-kicks-found", hits >= 7 && hits <= 11, "found \(hits) of 10 kicks")
        check("beat-retains-no-audio", det.retainedSamples == 0, "detector kept samples")
        check("beat-detector-tiny", MemoryLayout<BassBeatDetector>.size <= 64, "detector state is \(MemoryLayout<BassBeatDetector>.size) bytes")
        var quietDet = BassBeatDetector()
        var quietHits = 0
        for b in 0..<100 {
            let buf = [Float](repeating: 0.0005 * Float(b % 2), count: 1024)
            if quietDet.feed(buf, at: Double(b) * 0.02) != nil { quietHits += 1 }
        }
        check("beat-silence-none", quietHits == 0, "silence made \(quietHits) hits")

        // Calm pace
        check("calm-pace-range", [MoodReading.neutral, MoodReading(label: .storm, energy: 1, valence: 0, tempo: 180), MoodReading(label: .calm, energy: 0, valence: 1, tempo: 50)].allSatisfy { (0.9...1.25).contains(CalmMusicPace.scale(for: $0)) })
        check("calm-pace-none", CalmMusicPace.scale(for: nil) == 1)

        // Patterns
        let heavy = Array(repeating: MoodReading(label: .heavy, energy: 0.5, valence: 0.3, tempo: 90), count: 5)
        check("pattern-heavy-poem", MusicPattern.offer(recent: heavy, hour: 21, offeredToday: false) == .poem)
        check("pattern-once-a-day", MusicPattern.offer(recent: heavy, hour: 21, offeredToday: true) == .none)
        check("pattern-mixed-none", MusicPattern.offer(recent: [.neutral, .neutral, .neutral, .neutral, .neutral], hour: 13, offeredToday: false) == .none)

        // Mood playlists draft from the library and are not saved.
        let lib = [
            MoodPlaylist.Track(id: "1", title: "a", artist: "x", genres: ["Ambient"]),
            MoodPlaylist.Track(id: "2", title: "b", artist: "x", genres: ["Metal"]),
            MoodPlaylist.Track(id: "1", title: "a", artist: "x", genres: ["Ambient"]),
        ]
        check("playlist-draft-filters", MoodPlaylist.draft(for: .calm, from: lib).map(\.id) == ["1"])

        // No audio stored: the mic and recognition code must not write audio or signatures anywhere.
        if let hub = hubPath {
            let banned = ["AVAudioFile", "AVAudioRecorder", "write(to", "FileManager", "UserDefaults", "InlyProtectedPrefs", "SHSignature.dataRepresentation", ".dataRepresentation", "SwiftData", "modelContext", "URLSession"]
            for file in ["MusicMic.swift"] {
                let path = (hub as NSString).appendingPathComponent(file)
                guard let src = try? String(contentsOfFile: path, encoding: .utf8) else {
                    check("no-audio-stored-\(file)", false, "couldn't read \(path)")
                    continue
                }
                let code = src.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
                let found = banned.filter { code.contains($0) }
                check("no-audio-stored-\(file)", found.isEmpty, "found \(found)")
            }
            // Framework callbacks must never be MainActor-isolated (they arrive on background threads).
            let mic = (try? String(contentsOfFile: (hub as NSString).appendingPathComponent("MusicMic.swift"), encoding: .utf8)) ?? ""
            let bridge = (try? String(contentsOfFile: (hub as NSString).appendingPathComponent("InlyMusic.swift"), encoding: .utf8)) ?? ""
            check("worldwide-only-behind-flag", mic.contains("if worldwide {") && mic.components(separatedBy: "SHSession()").count == 2, "SHSession() (worldwide) reachable without its opt-in")
            check("isolation-tap-and-shazam-nonisolated", mic.contains("nonisolated final class MusicMicProcessor: NSObject, SHSessionDelegate"), "audio tap / ShazamKit delegate is not nonisolated")
            check("isolation-mic-permission-nonisolated", mic.contains("nonisolated static func ask()"), "mic permission callback could run MainActor code off-main")
            check("isolation-callbacks-hop-main", mic.contains("Task { @MainActor in onHit") && mic.contains("Task { @MainActor in onSong"), "callbacks don't hop to MainActor")
            check("isolation-musickit-nonisolated", bridge.contains("nonisolated enum MusicTransport") && !bridge.contains("@preconcurrency import MusicKit") && !bridge.contains("NotificationCenter.default.addObserver"), "MusicKit calls not isolated safely")
        } else {
            lines.append("SKIP  no-audio-stored  music  (no source path)")
        }
        lines.append("Music evals: \(passed) passed, \(failed) failed")
        return (passed, failed, lines)
    }
}
#endif
