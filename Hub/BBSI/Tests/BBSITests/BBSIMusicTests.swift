import Foundation
import Testing
@testable import BBSI

/// Music events (Inly Mic mode bass hits, song mood) must keep the sky deterministic,
/// never break the 4 s lightning gap, and survive Stay.
@MainActor
struct MusicEventTests {
    private func bassTimeline(seed: UInt64, seconds: Int, every: Int = 30) -> BBSITimeline {
        var t = BBSITimeline(params: .make(seed: seed))
        for i in 0..<(seconds * 60) {
            if i % every == 0 { t.inject(.bass, x: i % (every * 4) == 0 ? 1 : 0.6) }
            if i % 120 == 0 { t.inject(.mood, x: 0.9, y: 0.3) }
            t.stepForward()
        }
        return t
    }

    @Test func bassReplayIsExact() {
        let a = bassTimeline(seed: 99, seconds: 40)
        let b = bassTimeline(seed: 99, seconds: 40)
        #expect(a.head.fingerprint == b.head.fingerprint)
        for n in [0, 119, 600, 1337, 2399] {
            #expect(a.state(atStep: n).fingerprint == BBSIRewindCache(a).state(atStep: n).fingerprint, "step \(n)")
        }
    }

    @Test func bassStrikesButKeepsFourSecondGap() {
        var t = BBSITimeline(params: .make(seed: 5))
        var bolts: [Int] = []
        var last = t.head.boltStep
        for i in 0..<(60 * 60) {
            if i % 15 == 0 { t.inject(.bass, x: 1) }   // four strong hits a second, every second
            t.stepForward()
            if t.head.boltStep != last { bolts.append(t.head.boltStep); last = t.head.boltStep }
        }
        #expect(bolts.count >= 10, "bass made \(bolts.count) bolts in 60 s")
        for (a, b) in zip(bolts, bolts.dropFirst()) { #expect(b - a >= BBSISim.minBoltGap) }
    }

    @Test func reduceFlashingStillCapsMusicBolts() {
        var t = BBSITimeline(params: .make(seed: 5))
        t.inject(.bass, x: 1)
        t.step(count: 2)
        let s = t.head
        let full = BBSILook.flash(s, time: s.seconds + 0.2, reduceFlashing: false)
        let dim = BBSILook.flash(s, time: s.seconds + 0.2, reduceFlashing: true)
        #expect(dim <= full * 0.2 + 1e-6)
    }

    @Test func rainRisesWithTheBass() {
        let quiet = { () -> Float in var t = BBSITimeline(params: .make(seed: 12)); t.step(count: 1800); return t.head.rain }()
        let loud = bassTimeline(seed: 12, seconds: 30).head.rain
        #expect(loud > quiet + 0.05, "rain quiet \(quiet) loud \(loud)")
    }

    @Test func musicEventsSurviveStayRoundTrip() throws {
        let t = bassTimeline(seed: 31, seconds: 12)
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-music-\(UUID().uuidString)")
        let store = BBSIStore(directory: dir)
        try store.save(BBSISaved(version: BBSISaved.currentVersion, timeline: t, accumulator: 0, audio: BBSIAudioState(), savedAt: Date()))
        let back = try #require(store.load())
        #expect(back.timeline == t)
        #expect(back.timeline.musicEventCount == t.musicEventCount && t.musicEventCount > 0)
        store.clear()
    }

    @Test func oldTouchEventsStillDecode() throws {
        let json = #"{"step":12,"x":0.5,"y":-0.25}"#.data(using: .utf8)!
        let e = try JSONDecoder().decode(BBSIEvent.self, from: json)
        #expect(e.kind == .touch && e.step == 12)
    }

    @Test func engineThrottlesAndFiresBoltHook() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-hook-\(UUID().uuidString)")
        let engine = BBSIFeedEngine(store: BBSIStore(directory: dir), seed: 8675309, audio: false)
        var fired = 0
        engine.onBolt = { _, _ in fired += 1 }
        var now = 1000.0
        for i in 0..<(30 * 30) {
            engine.musicHit(strength: 1)           // asked every frame, logged at most twice a second
            if i % 30 == 0 { engine.musicMood(energy: 0.9, valence: 0.3) }
            _ = engine.frame(now: now)
            now += 1.0 / 30
        }
        #expect(engine.timeline.musicEventCount <= 30 * 2 + 15 + 2)
        #expect(fired >= 4, "bolt hook fired \(fired) times")
    }
}
