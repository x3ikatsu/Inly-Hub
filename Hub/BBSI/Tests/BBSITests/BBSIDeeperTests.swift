import Foundation
import Testing
@testable import BBSI

/// Deeper is the third Bloodbook choice (Stay, Deeper, Enough): depth 0→1→2,
/// a harder sky, logged so Stay and Enough replay it, never a forced bolt.
@MainActor
struct DeeperTests {
    private func run(_ e: BBSIFeedEngine, seconds: Double, from now: Double = 1000, dt: Double = 1.0 / 30) -> Double {
        var t = now
        let steps = Int((seconds / dt).rounded(.down))
        for _ in 0..<steps {
            _ = e.frame(now: t)
            t += dt
        }
        return t
    }

    @Test func deeperRaisesDepthAndCapsAtTwo() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-deeper-\(UUID().uuidString)")
        let e = BBSIFeedEngine(store: BBSIStore(directory: dir), seed: 17, audio: false)
        #expect(e.depth == 0)
        #expect(e.deeper() == true && e.depth == 1)
        _ = run(e, seconds: 0.2)
        #expect(e.deeper() == true && e.depth == 2)
        _ = run(e, seconds: 0.2)
        #expect(e.deeper() == false && e.depth == 2)
        #expect(e.timeline.events.filter { $0.kind == .deeper }.count == 3)
        #expect(e.timeline.events.filter { $0.kind == .deeper }.map { Int($0.x) } == [1, 2, 2])
    }

    @Test func stayAndEnoughDoNotChangeDepth() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-deeper-se-\(UUID().uuidString)")
        let e = BBSIFeedEngine(store: BBSIStore(directory: dir), seed: 3, audio: false)
        _ = e.deeper()
        _ = run(e, seconds: 0.2)
        #expect(e.depth == 1)
        e.stay()
        #expect(e.depth == 1 && e.stayed)
        e.enough()
        #expect(e.depth == 1 && e.mode == .unraveling)
    }

    @Test func deeperLeansTheSkyHarder() {
        let quiet: Float = {
            let e = BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("q-\(UUID().uuidString)")), seed: 42, audio: false)
            _ = run(e, seconds: 8)
            return e.timeline.head.dark + e.timeline.head.rain
        }()
        let loud: Float = {
            let e = BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("l-\(UUID().uuidString)")), seed: 42, audio: false)
            #expect(e.deeper())
            _ = run(e, seconds: 2)
            #expect(e.deeper())
            _ = run(e, seconds: 6)
            return e.timeline.head.dark + e.timeline.head.rain
        }()
        #expect(loud > quiet + 0.05, "deeper sky dark+rain quiet \(quiet) loud \(loud)")
    }

    @Test func deeperReplayIsExact() {
        func session() -> BBSIFeedEngine {
            let e = BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("r-\(UUID().uuidString)")), seed: 99, audio: false)
            var now = 1000.0
            now = run(e, seconds: 2, from: now)
            _ = e.deeper()
            now = run(e, seconds: 3, from: now)
            _ = e.deeper()
            _ = run(e, seconds: 5, from: now)
            return e
        }
        let a = session(), b = session()
        #expect(a.timeline.head.fingerprint == b.timeline.head.fingerprint)
        #expect(a.depth == 2 && b.depth == 2)
    }

    @Test func deeperDoesNotForceABoltOrBreakTheGap() {
        let e = BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("g-\(UUID().uuidString)")), seed: 5, audio: false)
        var bolts: [Int] = []
        var last = e.timeline.head.boltStep
        // Deeper at t=0, then again 0.5 s later (well inside the 4 s gap if a bolt had been forced).
        #expect(e.deeper())
        for i in 0..<(30 * 8) {
            if i == 15 { _ = e.deeper() }
            _ = e.frame(now: 1000 + Double(i) / 30)
            let step = e.timeline.head.boltStep
            if step != last { bolts.append(step); last = step }
        }
        for (a, b) in zip(bolts, bolts.dropFirst()) { #expect(b - a >= BBSISim.minBoltGap) }
    }

    @Test func deeperSurvivesStayRoundTrip() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-deeper-stay-\(UUID().uuidString)")
        let store = BBSIStore(directory: dir)
        let a = BBSIFeedEngine(store: store, seed: 31, audio: false)
        var now = run(a, seconds: 4)
        #expect(a.deeper())
        now = run(a, seconds: 3, from: now)
        #expect(a.deeper())
        _ = run(a, seconds: 2, from: now)
        a.stay()
        #expect(a.depth == 2)

        let b = BBSIFeedEngine(store: store, audio: false)
        #expect(b.resumed && b.depth == 2)
        #expect(b.timeline.head.fingerprint == a.timeline.head.fingerprint)
        #expect(BBSIFeedEngine.depth(in: b.timeline) == 2)
    }

    @Test func onChoiceRecordsAllThreeAtTheRightDepth() {
        let e = BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("c-\(UUID().uuidString)")), seed: 8, audio: false)
        var log: [(Int, BBSIAct)] = []
        e.onChoice = { depth, act in log.append((depth, act)) }
        e.stay()
        #expect(e.deeper())
        _ = run(e, seconds: 0.2)
        #expect(e.deeper())
        _ = run(e, seconds: 0.2)
        _ = e.deeper() // already at 2
        e.enough()
        #expect(log.map { $0.1 } == [.stay, .deeper, .deeper, .deeper, .enough])
        #expect(log.map { $0.0 } == [0, 0, 1, 2, 2])
    }

    @Test func deeperEventRoundTripsAndOldEventsStillDecode() throws {
        let ev = BBSIEvent(step: 40, x: 2, y: 0, kind: .deeper)
        let data = try JSONEncoder().encode(ev)
        let back = try JSONDecoder().decode(BBSIEvent.self, from: data)
        #expect(back.kind == .deeper && back.x == 2 && back.step == 40)
        let old = try JSONDecoder().decode(BBSIEvent.self, from: #"{"step":12,"x":0.5,"y":-0.25}"#.data(using: .utf8)!)
        #expect(old.kind == .touch)
    }

    @Test func deeperCueIsShortAndDistinct() {
        let s = BBSICue.stay.samples(sampleRate: 48_000, root: 52)
        let e = BBSICue.enough.samples(sampleRate: 48_000, root: 52)
        let d = BBSICue.deeper.samples(sampleRate: 48_000, root: 52)
        #expect(d.count < s.count && d.count < e.count)
        #expect(abs(Double(d.count) / 48_000 - 0.54) < 0.02)
        #expect(d != s && d != e)
        // Deterministic.
        #expect(d == BBSICue.deeper.samples(sampleRate: 48_000, root: 52))
    }
}
