// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook. The default sky is BBSI (seeded weather, lightning, rain; Hub/BBSI, polish pass 2).
// The original renderer stays in BloodbookView.swift as BloodbookLegacyView behind `useLegacy`.
// With the user's opt-in, song mood leans the weather and Mic mode bass hits drive rain and lightning.
// Every music signal is logged into the sky's own timeline, so Stay and Enough replay it exactly.

import Foundation
import Metal
import SwiftUI
import UIKit

enum BloodbookSky {
    static let legacyKey = InlySettingsKey.bloodbookLegacySky.rawValue

    /// Fallback flag: the legacy renderer, if set (or `-inlyBBLegacy YES`), or if Metal is missing.
    static var useLegacy: Bool {
        if UserDefaults.standard.bool(forKey: legacyKey) { return true }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: InlySettingsKey.bbLegacy.rawValue) { return true }
        #endif
        return MTLCreateSystemDefaultDevice() == nil
    }

    /// Per-strike sound hook (synth crack + sustained low roar, queued). Power already includes the flash caps.
    static var onStrike: ((_ power: Float, _ position: SIMD2<Float>) -> Void)?

    /// Session bias: local hour and month always; the song's mood only with "Bloodbook sky follows the song".
    @MainActor
    static func bias(music: InlyMusic) -> BBSIBias {
        var b = BBSIBias.local()
        #if DEBUG
        // Simulator clips only: `-inlyBBHour 17` starts the sky at that local hour.
        if let h = UserDefaults.standard.string(forKey: InlySettingsKey.bbHour.rawValue).flatMap(Int.init) { b.hour = h }
        #endif
        if music.consent.bloodbookReacts, music.song != nil {
            let m = music.mood
            b.mood = Float(min(1, max(-1, (m.valence - 0.5) * 2 - max(0, m.energy - 0.6) * 1.5)))
        }
        return b
    }
}

struct BloodbookView: View {
    var onClose: () -> Void
    /// When false, the sky stays mounted so BB/RR switching can restore it, but audio and the session pause.
    var isActive: Bool = true
    /// Extra space under the status bar for H3r's top BB/RR switch.
    var titleTopExtra: CGFloat = 0
    /// The intro tape plays once while this view stays mounted (BB/RR switches keep it).
    @State private var tapeFinished = false

    var body: some View {
        ZStack {
            if BloodbookSky.useLegacy {
                BloodbookLegacyView(onClose: onClose)
            } else {
                BloodbookSkyView(onClose: onClose, isActive: isActive, titleTopExtra: titleTopExtra)
            }
            if isActive, !tapeFinished {
                BloodbookTapeScreen(onFinished: { tapeFinished = true })
            }
        }
    }
}

struct BloodbookSkyView: View {
    /// The window's safe area (the host ignores it, so SwiftUI reports zero here).
    static var insets: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first?.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 54, left: 0, bottom: 34, right: 0)
    }

    var onClose: () -> Void
    var isActive: Bool = true
    var titleTopExtra: CGFloat = 0
    @State private var engine: BBSIFeedEngine?
    @State private var music = InlyMusic.shared
    @State private var sessionStart = Date()
    @State private var rsi = BBRsiSession()
    #if !INLY_ADMIN
    /// Zoey's voice at her four distances (spatial, on the phone). Pins are invisible: no marks, count or menu.
    @State private var zoeyVoice = BloodbookZoeyVoice()
    #endif
    #if INLY_ADMIN
    /// pub-her-look-around: look-around (Drag or Motion), the Deeper pin hunt, a freshly generated
    /// world each visit, and the rare lightning glitch. Only the artwork moves.
    @State private var explore = HerExplore.bloodbook
    /// Bumped when the lightning glitch cuts to a new location (a new sky engine).
    @State private var engineGeneration = 0
    #endif

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let engine {
                // Bloodbook fills the screen under the status bar and the H3r dock, so the
                // title drops below the status bar and Stay / Enough sit above the dock.
                #if INLY_ADMIN
                BBSIFeedView(engine: engine, showStats: Self.showStats,
                             controlsBottom: Self.insets.bottom + 124, titleTop: Self.insets.top + 4 + titleTopExtra, isActive: isActive, onClose: onClose)
                    .id(engineGeneration)
                    .transition(.opacity)
                    .modifier(HerLookGestures(explore: explore))
                HerPinLayer(explore: explore, engine: engine)
                #else
                BBSIFeedView(engine: engine, showStats: Self.showStats,
                             controlsBottom: Self.insets.bottom + 124, titleTop: Self.insets.top + 4 + titleTopExtra, isActive: isActive, onClose: onClose)
                    .transition(.opacity)
                // In the world, not a HUD: the flash, Zoey, the book and the body. Never takes a touch.
                BloodbookHuntLayer(engine: engine, isActive: isActive)
                #endif
            }
            MusicSkyTag(top: Self.insets.top + 50 + titleTopExtra)
                .animation(HubTheme.ease, value: music.song?.title)
            #if !INLY_ADMIN
            // Online (PLANNED, off in every public build): the Inly Red line floating just above the Hub nav.
            if BloodbookOnline.enabled, isActive {
                VStack {
                    Spacer()
                    BloodbookPostLine()
                        .padding(.bottom, Self.insets.bottom + 96)
                }
                .ignoresSafeArea()
            }
            #endif
            #if INLY_ADMIN
            // Living worlds (pub-her-living-worlds): the chapter and reports from while you were away. Fiction.
            // Only a chip over the sky; the artwork itself (pub-her-living-art) is untouched.
            VStack {
                LivingWorldChip(world: .bloodbook)
                    .padding(.top, Self.insets.top + 84 + titleTopExtra)
                // pub-her-look-around: "2 of 5 found" while Deeper, under the chip.
                HerPinCount(explore: explore)
                    .padding(.top, 8)
                Spacer()
            }
            .opacity(isActive ? 1 : 0)
            // pub-her-look-around: the Drag / Motion switch, top right, level with the title.
            VStack {
                HStack {
                    Spacer()
                    LookModeToggle(look: explore.look)
                        .padding(.trailing, 16)
                }
                .padding(.top, Self.insets.top + 2 + titleTopExtra)
                Spacer()
            }
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            HerGlitchCaption(explore: explore)
                .padding(.bottom, Self.insets.bottom + 196)
            #endif
        }
        .onAppear { if isActive { open() } }
        .onDisappear(perform: close)
        .onChange(of: isActive) { _, active in
            if active { open() } else { close() }
        }
        .onChange(of: music.beat) { _, _ in
            guard music.consent.bloodbookReacts, music.consent.canListen else { return }
            engine?.musicHit(strength: music.lastHit)
        }
        #if !INLY_ADMIN
        .task(id: engine.map { ObjectIdentifier($0) }) {
            // Zoey's voice follows her distance, a few times a second; a step closer is a small tap.
            var last: BBSIZoeyTier = .none
            while !Task.isCancelled {
                if let engine {
                    let h = engine.hunt
                    let b = engine.look360?.basis ?? (right: SIMD3<Float>(1, 0, 0), up: SIMD3<Float>(0, 1, 0), forward: SIMD3<Float>(0, 0, 1))
                    let live = isActive && engine.mode == .forward
                    zoeyVoice.update(tier: live ? h.zoey : .none, at: h.zoeyDirection, forward: b.forward, up: b.up, active: live)
                    if live, h.zoey > last, h.zoey != .none { BloodbookHuntHaptics.nearer(h.zoey) }
                    last = live ? h.zoey : .none
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        #endif
        .task(id: engine == nil) {
            // Song mood, at most every 2 s, only while the sky follows the song.
            while !Task.isCancelled {
                if let engine, music.consent.bloodbookReacts, music.song != nil {
                    engine.musicMood(energy: music.mood.energy, valence: music.mood.valence)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static var showStats: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: InlySettingsKey.bbsiStats.rawValue)
        #else
        false
        #endif
    }

    private func open() {
        sessionStart = Date()
        CalmSession.shared.start(kind: .bloodbook)
        if engine == nil {
            // Mic mode hears the room, so the sky's own soundscape stays quiet; the music is the soundtrack.
            let listening = music.consent.bloodbookReacts && music.consent.canListen
            #if INLY_ADMIN
            // pub-her-look-around: a freshly generated world for this visit (or the kept one).
            explore.prepareVisit()
            let e = makeAdminEngine(skySeed: explore.skySeedForFreshSky(), listening: listening)
            #else
            #if DEBUG
            // Simulator clips only: `-inlyBBSeed N` repeats one sky.
            let debugSeed = UserDefaults.standard.string(forKey: InlySettingsKey.bbSeed.rawValue).flatMap(UInt64.init)
            let e = BBSIFeedEngine(bias: BloodbookSky.bias(music: music), seed: debugSeed, audio: !listening)
            #else
            let e = BBSIFeedEngine(bias: BloodbookSky.bias(music: music), audio: !listening)
            #endif
            #endif
            e.onBolt = { power, pos in BloodbookSky.onStrike?(power, pos) }
            #if INLY_ADMIN
            wireAdmin(e)
            explore.attach(e)
            #else
            e.onChoice = { depth, act in rsi.note(depth: depth, act: act) }
            e.hunt.onFind = { first in BloodbookHuntHaptics.found(first: first) }
            #endif
            withAnimation(HubTheme.stateIn) { engine = e }
        }
        #if INLY_ADMIN
        if explore.needsNewWorld() {
            // A new visit (or a return after Enough): regenerate the world. The sky engine stays,
            // so a kept Stay is untouched; only the framing, pins and reports are new.
            explore.prepareVisit()
        }
        if let engine { explore.attach(engine) }
        explore.onRelocate = { skySeed, depth in relocate(skySeed: skySeed, depth: depth) }
        explore.resume()
        #endif
        if music.consent.bloodbookReacts { music.startListening() }
    }

    #if INLY_ADMIN
    private func makeAdminEngine(skySeed: UInt64?, listening: Bool) -> BBSIFeedEngine {
        // Living worlds: a storm outside (opt-in weather) leans tonight's sky; the song's mood still wins.
        var bias = BloodbookSky.bias(music: music)
        LivingWorlds.shared.lean(&bias)
        return BBSIFeedEngine(bias: bias, seed: skySeed, audio: !listening)
    }

    private func wireAdmin(_ e: BBSIFeedEngine) {
        e.onChoice = { depth, act in
            rsi.note(depth: depth, act: act)
            LivingWorlds.shared.choose(.bloodbook, act)
            explore.choice(act, depthBefore: depth)
        }
    }

    /// Lightning glitch: cut to a freshly generated location (a new sky) at the same depth.
    private func relocate(skySeed: UInt64, depth: Int) {
        guard engine != nil else { return }
        let listening = music.consent.bloodbookReacts && music.consent.canListen
        engine?.sound?.stop()
        let e = makeAdminEngine(skySeed: skySeed, listening: listening)
        e.onBolt = { power, pos in BloodbookSky.onStrike?(power, pos) }
        // Carry the depth over without logging new choices, then wire the callbacks.
        for _ in 0..<max(0, min(depth, 2)) { e.deeper() }
        e.living.snap(depth: depth, act: .deeper)
        wireAdmin(e)
        explore.attach(e)
        engine = e
        engineGeneration += 1
    }
    #endif

    private func close() {
        #if INLY_ADMIN
        explore.pause()
        #else
        zoeyVoice.stop()
        #endif
        music.stopListening()
        CalmSession.shared.end()
        let start = sessionStart
        let end = Date()
        Task { await HealthBridge.saveMindfulSession(start: start, end: end) }
    }
}


/// Session-scoped book of Stay / Deeper / Enough, written on Enough. A class so
/// the engine's escaping callback can mutate it.
@MainActor
private final class BBRsiSession {
    private var book = BBRsi.load()
    private var turns: [BBTurn] = []

    func note(depth: Int, act: BBSIAct) {
        let mapped: BBAct
        switch act {
        case .stay: mapped = .stay
        case .deeper: mapped = .deeper
        case .enough: mapped = .enough
        }
        turns.append(BBTurn(depth: depth, action: mapped))
        if act == .enough {
            book = BBRsi.finish(book, turns: turns, verified: true)
            BBRsi.save(book)
            turns = []
        }
    }
}
