// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-her-look-around: one explorer per world (Bloodbook, RR). Owns look-around, the world built for this
// visit, Bloodbook's pin hunt in Deeper, and the rare lightning glitch. Image only; no layout changes.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import AVFoundation
import Foundation
import MediaAccessibility
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class HerExplore {
    static let bloodbook = HerExplore(.bloodbook, camera: .bloodbook)
    static let rr = HerExplore(.rr, camera: .rr)

    static let caption = "Suck it up buttercup, someone else is gonna get it."
    /// A new visit after this long away (switching BB/RR in between keeps the same world).
    static let revisitAfter: TimeInterval = 10 * 60
    static let minGlitchGap: TimeInterval = 180

    let kind: LWWorld
    let look: LookAroundController
    private(set) var world: HerWorld?
    private(set) var found: Set<String> = []
    private(set) var depth = 0
    /// Pin whose report is open.
    var openPin: HerPin?
    /// Inly SI's line after a glitch (always captioned).
    private(set) var captionText: String?
    private(set) var glitching = false
    private(set) var glitchCount = 0

    @ObservationIgnored var onRelocate: ((UInt64, Int) -> Void)?
    @ObservationIgnored private weak var engine: BBSIFeedEngine?
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var deeperSince: Date?
    @ObservationIgnored private var lastGlitch: Date?
    @ObservationIgnored private var dwellStart: [String: Date] = [:]
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var checks = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var stormy = false

    init(_ kind: LWWorld, camera: LivingArtCamera) {
        self.kind = kind
        look = LookAroundController(world: kind, camera: camera)
    }

    var camera: LivingArtCamera { look.camera }

    // MARK: Visits

    func needsNewWorld(now: Date = Date()) -> Bool {
        guard world != nil else { return true }
        if ended { return true }
        if let p = pausedAt, now.timeIntervalSince(p) > Self.revisitAfter { return true }
        return false
    }

    /// Builds this visit's world (or keeps the current one inside the same session).
    func prepareVisit(now: Date = Date()) {
        guard needsNewWorld(now: now) else { return }
        build(seed: nil, now: now, reason: ended ? "after-enough" : (world == nil ? "first-open" : "return"))
    }

    /// A kept Stay resumes its own sky; otherwise the sky is this world's.
    func skySeedForFreshSky() -> UInt64? {
        guard let world, BBSIStore.standard.load() == nil else { return nil }
        return world.skySeed
    }

    private func inputs(now: Date) -> (HerWorldInputs, LWState, LWConditions) {
        let lw = LivingWorlds.shared
        let s = lw.state(kind)
        let c = lw.conditions
        let visitKey = "inly.lookAround.\(kind.rawValue).visits"
        let lastKey = "inly.lookAround.\(kind.rawValue).lastVisit"
        let visit = UserDefaults.standard.integer(forKey: visitKey) + 1
        UserDefaults.standard.set(visit, forKey: visitKey)
        let last = UserDefaults.standard.object(forKey: lastKey) as? Date ?? now
        UserDefaults.standard.set(now, forKey: lastKey)
        let decided = s.reports.filter { $0.belief != 0 }
        let wrong = decided.filter(\.misleading)
        let right = decided.filter { !$0.misleading }
        let credulity = wrong.isEmpty ? 0 : Double(wrong.filter { $0.belief > 0 }.count) / Double(wrong.count)
        let skepticism = right.isEmpty ? 0 : Double(right.filter { $0.belief < 0 }.count) / Double(right.count)
        let weather = c.weather.map { $0.stormy ? "storm" : ($0.rainy ? "rain" : "clear") } ?? "unknown"
        let input = HerWorldInputs(hour: c.hour, weather: weather, moonAgeTenths: Int(LWMoon.phase(at: now).age * 10),
                                   worldSeed: s.seed, worldStep: s.step, tensionPct: Int(s.tension * 100),
                                   minutesAway: max(0, Int(now.timeIntervalSince(last) / 60)),
                                   credulityPct: Int(credulity * 100), skepticismPct: Int(skepticism * 100), visit: visit)
        return (input, s, c)
    }

    private func build(seed forced: UInt64?, now: Date, reason: String) {
        let (input, s, c) = inputs(now: now)
        var seed = forced ?? input.seed
        var pinStormy = c.stormy
        var pinTension = s.tension
        #if DEBUG
        if forced == nil, let d = UserDefaults.standard.string(forKey: "inlyWorldSeed"), let v = UInt64(d) {
            seed = v
            // A pinned test seed must rebuild the same world every time. Pin counts also read the live storm and
            // the world's tension, which drift between launches (run 20261117-231252: 5 pins, then 6, same seed),
            // so a debug seed holds those two at fixed values. Debug builds only; shipping worlds are unchanged.
            pinStormy = false
            pinTension = 0.5
        }
        #endif
        stormy = c.stormy
        let credulity = Double(input.credulityPct) / 100
        let w = HerWorld.build(kind, seed: seed, inputs: input, stormy: pinStormy, rainy: c.rainy, night: c.night,
                               moonEdge: c.moon == .full || c.moon == .new, tension: pinTension, credulity: credulity, at: now)
        world = w
        found = []
        dwellStart = [:]
        ended = false
        openPin = nil
        look.frame(w.framing)
        engine?.living.focus = camera.focus
        engine?.living.focusTarget = camera.focus
        HerCore.log("world.visit", "world.generated",
                    summary: "\(kind.name) built a new world (\(w.pins.count) hidden pins)",
                    ["world": kind.rawValue, "seed": String(seed), "reason": reason, "framingX": String(format: "%.3f", w.framing.x),
                     "framingY": String(format: "%.3f", w.framing.y), "pins": String(w.pins.count),
                     "pinsLayer2": String(w.pins.filter { $0.layer == 2 }.count),
                     "meanReliability": String(format: "%.2f", w.meanReliability), "skySeed": String(w.skySeed),
                     "glitchPerMinute": String(format: "%.3f", w.glitchPerMinute),
                     "inputs": (try? String(data: JSONEncoder().encode(input), encoding: .utf8)) ?? ""])
    }

    func attach(_ e: BBSIFeedEngine) {
        engine = e
        e.camera = camera
        e.living.focus = camera.focus
        e.living.focusTarget = camera.focus
        depth = e.depth
        look.currentZoom = { [weak e] in max(e?.living.zoom ?? 1, LookAroundController.zoomFloor) }
    }

    func resume() {
        pausedAt = nil
        look.activate()
        guard kind == .bloodbook, watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.tick()
            }
        }
    }

    func pause() {
        pausedAt = Date()
        look.deactivate()
        watch?.cancel()
        watch = nil
        dwellStart = [:]
    }

    func choice(_ act: BBSIAct, depthBefore: Int) {
        switch act {
        case .deeper:
            depth = min(2, depthBefore + 1)
            if deeperSince == nil { deeperSince = Date() }
        case .enough:
            // Enough eases out and hides the pins; the next visit builds a new world.
            depth = 0
            ended = true
            deeperSince = nil
            openPin = nil
        case .stay:
            break
        }
    }

    // MARK: Pins

    var visiblePins: [HerPin] { (world?.pins ?? []).filter { $0.layer <= depth } }
    var foundVisible: Int { visiblePins.filter { found.contains($0.id) }.count }

    /// 0 (hidden) ... 1 (vivid): faint at first, stronger the deeper in and the nearer the middle of the view.
    static func strength(screen: SIMD2<Float>, zoom: Float) -> Float {
        let zf = min(max((zoom - 1.2) / (LivingArtLook.zoomDepth2 - 1.2), 0), 1)
        let d = ((screen.x - 0.5) * (screen.x - 0.5) + (screen.y - 0.5) * (screen.y - 0.5)).squareRoot()
        let near = 1 - min(d / 0.5, 1)
        return min(1, 0.10 + 0.5 * zf + 0.4 * near * near)
    }

    func screenPoint(_ p: HerPin) -> SIMD2<Float>? {
        guard let e = engine else { return nil }
        return e.living.screenPoint(ofArtwork: p.position)
    }

    var currentZoom: Float { max(engine?.living.zoom ?? 1, LookAroundController.zoomFloor) }

    func tap(at uv: SIMD2<Float>, aspect: Float) {
        guard kind == .bloodbook, depth > 0, currentZoom > 1.25, !glitching else { return }
        var best: (HerPin, Float)?
        for p in visiblePins where !found.contains(p.id) {
            guard let s = screenPoint(p) else { continue }
            let d = SIMD2(s.x - uv.x, (s.y - uv.y) / max(aspect, 0.1))
            let dist = (d.x * d.x + d.y * d.y).squareRoot()
            if dist < 0.075, dist < (best?.1 ?? 1) { best = (p, dist) }
        }
        if let (p, _) = best { find(p, how: "tap") }
    }

    func find(_ p: HerPin, how: String) {
        guard !found.contains(p.id) else { return }
        found.insert(p.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
        LivingWorlds.shared.plant(kind, p.report)
        openPin = p
        UIAccessibility.post(notification: .announcement, argument: "Found a pin. \(foundVisible) of \(visiblePins.count) found.")
        HerCore.log("world.report", "look.pin.found", summary: "Found a pin in \(kind.name): \(p.report.headline)",
                    ["world": kind.rawValue, "seed": String(world?.seed ?? 0), "pin": p.id, "layer": String(p.layer),
                     "reliability": String(format: "%.2f", p.report.reliability), "how": how,
                     "found": String(foundVisible), "total": String(visiblePins.count), "mode": look.mode.rawValue])
    }

    func believe(_ p: HerPin, _ v: Int) {
        LivingWorlds.shared.believe(kind, report: p.report.id, v)
        HerCore.log("world.belief", "look.pin.belief", ["world": kind.rawValue, "seed": String(world?.seed ?? 0),
                                                         "pin": p.id, "belief": String(belief(p)), "layer": String(p.layer)])
    }

    func belief(_ p: HerPin) -> Int {
        LivingWorlds.shared.state(kind).reports.first { $0.id == p.report.id }?.belief ?? 0
    }

    /// VoiceOver / Switch Control: turn the camera toward the nearest unfound pin.
    func lookTowardNextPin() {
        guard let p = visiblePins.first(where: { !found.contains($0.id) }) else { return }
        let z = currentZoom
        let f = (SIMD2<Float>(repeating: 0.5) - p.position * z) / (1 - z)
        look.frame(LookAroundController.clamp(f))
    }

    // MARK: Watch (10 Hz while Bloodbook is on screen)

    private func tick() {
        guard kind == .bloodbook, let e = engine, !glitching, openPin == nil else { return }
        // Dwell: hold a pin near the middle of the view for 0.7 s (Motion mode has no finger).
        if depth > 0, currentZoom > 1.25 {
            let now = Date()
            for p in visiblePins where !found.contains(p.id) {
                guard let s = screenPoint(p) else { continue }
                let d = ((s.x - 0.5) * (s.x - 0.5) + (s.y - 0.5) * (s.y - 0.5)).squareRoot()
                if d < 0.06 {
                    let start = dwellStart[p.id] ?? now
                    dwellStart[p.id] = start
                    if now.timeIntervalSince(start) > 0.7 { find(p, how: "dwell"); break }
                } else {
                    dwellStart[p.id] = nil
                }
            }
        }
        checks += 1
        if checks % 50 == 0 { maybeGlitch(e) }   // every 5 s
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "inlyGlitchNow"), depth > 0, glitchCount == 0,
           let since = deeperSince, Date().timeIntervalSince(since) > 4 {
            glitch(reason: "debug")
        }
        if UserDefaults.standard.bool(forKey: "inlyPinFindDemo"), depth > 0, found.isEmpty,
           let since = deeperSince, Date().timeIntervalSince(since) > 3, let p = visiblePins.first {
            find(p, how: "debug")
        }
        #endif
    }

    // MARK: Lightning glitch

    /// Rare and tied to the world: storms, staying Deeper a long time, and this world's own seeded chance.
    /// Never during the first-run intro, never on a kept Stay, never within 3 minutes of the last one.
    static func glitchChance(perMinute base: Double, stormy: Bool, secondsDeeper: Double) -> Double {
        var p = base
        if stormy { p += 0.06 }
        if secondsDeeper > 120 { p += 0.08 }
        if secondsDeeper > 300 { p += 0.10 }
        return min(p, 0.35) / 12   // per 5-second check
    }

    private func maybeGlitch(_ e: BBSIFeedEngine) {
        guard let w = world, depth > 0, e.mode == .forward, !e.stayed,
              UserDefaults.standard.bool(forKey: InlyTutorialMemory.seenKey),
              look.isActive, let since = deeperSince else { return }
        let deeperFor = Date().timeIntervalSince(since)
        guard deeperFor > 20 else { return }
        if let last = lastGlitch, Date().timeIntervalSince(last) < Self.minGlitchGap { return }
        var r = LWRandom(state: w.seed ^ UInt64(checks))
        let p = Self.glitchChance(perMinute: w.glitchPerMinute, stormy: stormy, secondsDeeper: deeperFor)
        if r.unit() < p { glitch(reason: stormy ? "storm" : (deeperFor > 120 ? "deeper-long" : "seeded")) }
    }

    func glitch(reason: String) {
        guard kind == .bloodbook, !glitching, let old = world else { return }
        glitching = true
        lastGlitch = Date()
        glitchCount += 1
        let next = HerWorld.glitchSeed(after: old.seed, count: glitchCount)
        let lost = old.pins.filter { !found.contains($0.id) }.count
        let keepDepth = depth
        HerCore.log("world.choice", "look.glitch", summary: "Lightning cut \(kind.name) to a new location; \(lost) pins lost",
                    ["world": kind.rawValue, "seed": String(old.seed), "nextSeed": String(next), "reason": reason,
                     "lost": String(lost), "depth": String(keepDepth), "reduceMotion": String(LookAroundController.reduceMotion)])
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        let reduce = LookAroundController.reduceMotion
        let dim = UserDefaults.standard.bool(forKey: BBSIFeedView.reduceFlashingKey) || MADimFlashingLightsEnabled()
        Task { [weak self] in
            guard let self else { return }
            await self.playGlitch(reduce: reduce, dimFlash: dim) {
                self.build(seed: next, now: Date(), reason: "glitch")
                self.onRelocate?(self.world?.skySeed ?? next, keepDepth)
                self.depth = keepDepth
                self.deeperSince = Date()
            }
            self.glitching = false
            self.speakLine()
        }
    }

    /// One flash (never more than one per glitch, glitches at least 3 minutes apart: well under WCAG 2.3.1's
    /// three flashes a second), pale and low-saturation, never full-screen saturated red. The tear pattern
    /// changes at most every 0.4 s. Reduce Motion: no flash, no tear, a soft fade through black.
    private func playGlitch(reduce: Bool, dimFlash: Bool, cut: () -> Void) async {
        let cam = camera
        let fps = 30.0
        func frames(_ seconds: Double, _ body: (Double) -> Void) async {
            let n = max(1, Int(seconds * fps))
            for i in 1...n {
                body(Double(i) / Double(n))
                try? await Task.sleep(for: .milliseconds(Int(1000 / fps)))
            }
        }
        if reduce {
            await frames(0.5) { t in cam.flash = -Float(t) }
            cut()
            await frames(0.6) { t in cam.flash = -Float(1 - t) }
            cam.flash = 0
            return
        }
        let peak: Float = dimFlash ? 0.25 : 0.85
        cam.glitchSeed = Float(Int.random(in: 1...997))
        await frames(0.09) { t in cam.flash = peak * Float(t); cam.glitch = Float(t) * 0.6 }
        await frames(0.36) { t in cam.flash = peak * Float(1 - t) * Float(1 - t); cam.glitch = 0.6 + 0.4 * Float(t) }
        cam.flash = 0
        cam.glitchSeed += 17
        cut()
        await frames(0.4) { _ in cam.glitch = 1 }
        cam.glitchSeed += 17
        await frames(0.45) { t in cam.glitch = Float(1 - t) }
        cam.glitch = 0
    }

    /// Inly SI's on-device voice (tiny-voca F2, rendered on Ry's own machines, bundled). Captions always.
    /// Plays only if the Inly SI voice is on (Settings → Voice / Calm levels); uses the ambient audio
    /// category, so the silent switch mutes it, unless Bloodbook's audio already holds another category.
    private func speakLine() {
        captionText = Self.caption
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: "Inly SI: \(Self.caption)")
        } else if CalmAudioPrefs.voiceAudible, let url = Bundle.main.url(forResource: "inlysi_buttercup", withExtension: "m4a") {
            let volume = Float(min(1, 0.45 + CalmAudioPrefs.voiceVolume * 0.6))
            InlyAudioSession.activate({ session in
                if session.category == .ambient || session.category == .soloAmbient {
                    try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                    try session.setActive(true)
                }
            }) { [weak self] _ in
                guard let self, self.captionText != nil, let p = try? AVAudioPlayer(contentsOf: url) else { return }
                p.volume = volume
                p.play()
                self.player = p
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.2))
            self?.captionText = nil
            self?.player = nil
        }
    }
}
