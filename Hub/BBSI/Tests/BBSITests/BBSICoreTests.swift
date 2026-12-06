import AVFoundation
import Foundation
import Testing
@testable import BBSI

@MainActor
struct DeterminismTests {
    @Test func sameSeedSameStates() {
        var a = BBSITimeline(params: .make(seed: 42))
        var b = BBSITimeline(params: .make(seed: 42))
        a.step(count: 1800)
        b.step(count: 1800)
        #expect(a.head.fingerprint == b.head.fingerprint)
        #expect(a == b)
    }

    @Test func differentSeedsDiffer() {
        let p1 = BBSIParams.make(seed: 1), p2 = BBSIParams.make(seed: 2)
        #expect(p1 != p2)
        var a = BBSITimeline(params: p1), b = BBSITimeline(params: p2)
        a.step(count: 300)
        b.step(count: 300)
        #expect(a.head.fingerprint != b.head.fingerprint)
    }

    @Test func replayFromSnapshotsIsExact() {
        var t = BBSITimeline(params: .make(seed: 7))
        var live: [Int: UInt64] = [0: t.head.fingerprint]
        for i in 1...1500 {
            if i == 200 || i == 641 || i == 1203 { t.inject(x: 0.1, y: -0.2) }
            t.stepForward()
            live[t.head.step] = t.head.fingerprint
        }
        for n in [0, 1, 119, 120, 121, 200, 201, 642, 777, 1204, 1499, 1500] {
            #expect(t.state(atStep: n).fingerprint == live[n], "step \(n)")
        }
        let cache = BBSIRewindCache(t)
        for n in stride(from: 1500, through: 0, by: -37) {
            #expect(cache.state(atStep: n).fingerprint == live[n], "cache step \(n)")
        }
        #expect(t.snapshotCount == 1500 / BBSITimeline.snapshotEvery + 1)
    }

    @Test func sameSeedSamePixels() throws {
        let gpu = try #require(BBSIGPU.shared)
        func pixels(_ seed: UInt64) -> [UInt8] {
            var t = BBSITimeline(params: .make(seed: seed))
            t.step(count: 900)
            return gpu.renderBGRA(BBSIFrame(state: t.head, time: t.seconds, params: t.params), width: 240, height: 520, sceneScale: 0.5)
        }
        let a = pixels(99), b = pixels(99), c = pixels(100)
        #expect(!a.isEmpty)
        #expect(a == b)
        #expect(a != c)
    }

    @Test func biasLeansCalmer() {
        let base = BBSIParams.make(seed: 5)
        let tense = BBSIParams.make(seed: 5, bias: BBSIBias(hour: 23, mood: -1))
        #expect(tense.calmHalf < base.calmHalf)
        #expect(tense.stormMax < base.stormMax)
        #expect(tense.bpm < base.bpm)
        #expect(tense.startHour == 23.5)
        let july = BBSIParams.make(seed: 5, bias: BBSIBias(month: 7)), jan = BBSIParams.make(seed: 5, bias: BBSIBias(month: 1))
        #expect(july.season > 0.9 && jan.season < 0.1)
    }
}

@MainActor
struct WeatherTests {
    /// Every session walks the state machine; across seeds all five phases
    /// appear, with smooth (bounded-velocity) transitions.
    @Test func stateMachineVisitsAllPhasesSmoothly() {
        var seen = Set<Int>()
        for seed: UInt64 in 1...12 {
            var t = BBSITimeline(params: .make(seed: seed))
            var last = t.head.wx
            for _ in 0..<(60 * 600) {
                t.stepForward()
                seen.insert(t.head.phase)
                let d = t.head.wx - last
                for i in 0..<8 { #expect(abs(d[i]) < 0.01) }
                last = t.head.wx
                if seen.count == 5 { break }
            }
        }
        #expect(seen.count == 5)
    }

    @Test func lightningIsNeverFasterThanOnePer4s() {
        var t = BBSITimeline(params: .make(seed: 3, bias: BBSIBias(month: 7)))
        var bolts: [Int] = []
        var lastBolt = t.head.boltStep
        for _ in 0..<(60 * 1200) {
            t.stepForward()
            if t.head.boltStep != lastBolt { bolts.append(t.head.boltStep); lastBolt = t.head.boltStep }
        }
        for (a, b) in zip(bolts, bolts.dropFirst()) { #expect(b - a >= BBSISim.minBoltGap) }
        // Reduce flashing caps peak flash at 20%.
        var s = t.head
        s.boltStep = 0
        s.boltPower = 1
        var peak: Float = 0, peakR: Float = 0
        for i in 0..<240 {
            peak = max(peak, BBSILook.flash(s, time: Double(i) / 60, reduceFlashing: false))
            peakR = max(peakR, BBSILook.flash(s, time: Double(i) / 60, reduceFlashing: true))
        }
        #expect(peak < 0.8 && peakR <= 0.2 * peak + 1e-4)
    }

    @Test func sessionsDriftCalmer() {
        let p = BBSIParams.make(seed: 21)
        let early = BBSISim.target(.storm, p, calm: BBSISim.calm(0, p))
        let late = BBSISim.target(.storm, p, calm: BBSISim.calm(1800, p))
        #expect(late[3] < early[3] && late[4] < early[4])
    }

    @Test func gustEventsReplayExactly() {
        var t = BBSITimeline(params: .make(seed: 8))
        t.step(count: 300)
        t.inject(x: 0.3, y: -0.2)
        t.step(count: 600)
        #expect(t.state(atStep: 900).fingerprint == t.head.fingerprint)
        #expect(t.state(atStep: 301).gust > 0)
    }
}

@MainActor
struct StretchTests {
    @Test func durationBounds() {
        #expect(BBSIStretch.duration(forSpent: 10) == 360)
        #expect(BBSIStretch.duration(forSpent: 120) == 360)
        #expect(BBSIStretch.duration(forSpent: 1800) == 600)
        #expect(BBSIStretch.duration(forSpent: 7200) == 600)
        var last = 0.0
        for s in stride(from: 0.0, through: 3600, by: 30) {
            let d = BBSIStretch.duration(forSpent: s)
            #expect(d >= last && d >= 360 && d <= 600)
            last = d
        }
        let mid = BBSIStretch.duration(forSpent: 960)
        #expect(mid > 470 && mid < 490)
    }

    @Test func simTimeEndsExactlyAtZero() {
        #expect(BBSIStretch.simTime(progress: 0, from: 300) == 300)
        #expect(BBSIStretch.simTime(progress: 1, from: 300) == 0)
        #expect(BBSIStretch.simTime(progress: 1.2, from: 300) == 0)
        var last = 301.0
        for i in 0...1000 {
            let t = BBSIStretch.simTime(progress: Double(i) / 1000, from: 300)
            #expect(t <= last)
            last = t
        }
    }

    @Test func rateIntegratesToSpentTime() {
        let from = 240.0, d = BBSIStretch.duration(forSpent: from)
        var sum = 0.0
        let n = 20000
        for i in 0..<n { sum += BBSIStretch.rate(progress: (Double(i) + 0.5) / Double(n), from: from, duration: d) * d / Double(n) }
        #expect(abs(sum - from) < 1e-3)
        #expect(BBSIStretch.rate(progress: 0, from: from, duration: d) == 0)
        #expect(BBSIStretch.rate(progress: 1, from: from, duration: d) == 0)
    }
}

@MainActor
struct ReverseTests {
    static func tempStore() -> BBSIStore {
        BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-\(UUID().uuidString)"))
    }

    static func run(_ e: BBSIFeedEngine, seconds: Double, from start: Double = 0, dt: Double = 1.0 / 60) -> Double {
        var now = start
        let end = start + seconds
        while now < end {
            now += dt
            _ = e.frame(now: now)
        }
        return now
    }

    @Test func enoughReachesFrameZeroExactly() throws {
        let e = BBSIFeedEngine(store: Self.tempStore(), seed: 2024, audio: false)
        e.reduceFlashing = true
        var now = Self.run(e, seconds: 25)
        e.touch(u: 0.3, v: 0.4, aspect: 0.46)
        now = Self.run(e, seconds: 20, from: now)
        let spent = e.seconds
        #expect(spent > 44 && spent < 46)
        e.enough()
        #expect(e.mode == .unraveling)
        #expect(e.unravelDuration == 360)

        let last = e.unravelFrame(progress: 1)
        let initial = BBSISim.initial(e.params)
        #expect(last.state.fingerprint == initial.fingerprint)
        #expect(last.state.step == 0)
        #expect(last.time == 0)

        // Drive the real clock to the end (10x demo speed to keep the test quick).
        e.demoSpeed = 10
        var guardCount = 0
        while e.mode == .unraveling, guardCount < 100_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        #expect(e.mode == .resting)
        let rest = e.frame(now: now + 0.1)
        #expect(rest.state.fingerprint == initial.fingerprint)

        // Same pixels as the forward film's very first frame (enhanced).
        let gpu = try #require(BBSIGPU.shared)
        let a = gpu.renderBGRA(rest, width: 180, height: 390, sceneScale: 0.75)
        let b = gpu.renderBGRA(BBSIFrame(state: initial, time: 0, params: e.params, enhanced: true, unravel: 1, reduceFlashing: true), width: 180, height: 390, sceneScale: 0.75)
        #expect(a == b)
    }

    @Test func reversePassesThroughRecordedStates() {
        let e = BBSIFeedEngine(store: Self.tempStore(), seed: 77, audio: false)
        _ = Self.run(e, seconds: 30)
        let tl = e.timeline
        e.enough()
        for i in stride(from: 0, through: 100, by: 5) {
            let p = Double(i) / 100
            let f = e.unravelFrame(progress: p)
            let t = BBSIStretch.simTime(progress: p, from: tl.seconds)
            let n = Int(floor(t * 60))
            #expect(abs(f.time - t) < 1e-9)
            if t * 60 == Double(n) { #expect(f.state.fingerprint == tl.state(atStep: n).fingerprint) }
            #expect(f.enhanced)
        }
    }

    @Test func stopPartwayKeepsTimeGivenBack() {
        let e = BBSIFeedEngine(store: Self.tempStore(), seed: 11, audio: false)
        var now = Self.run(e, seconds: 30)
        e.enough()
        e.demoSpeed = 20
        now = Self.run(e, seconds: 9, from: now, dt: 0.05)
        let at = e.stats.step
        _ = at
        e.stopUnravel()
        #expect(e.mode == .forward)
        #expect(e.seconds < 30)
        _ = Self.run(e, seconds: 1, from: now)
        #expect(e.mode == .forward)
    }
}

@MainActor
struct StayTests {
    @Test func stayRoundTripResumesExactly() throws {
        let store = ReverseTests.tempStore()
        let a = BBSIFeedEngine(store: store, seed: 31337, audio: false)
        var now = ReverseTests.run(a, seconds: 12)
        a.touch(u: 0.7, v: 0.2, aspect: 0.46)
        now = ReverseTests.run(a, seconds: 7.3, from: now)
        a.stay()
        #expect(store.hasStay)

        let b = BBSIFeedEngine(store: store, audio: false)
        #expect(b.resumed && b.stayed)
        #expect(b.timeline == a.timeline)
        #expect(b.timeline.head.fingerprint == a.timeline.head.fingerprint)
        #expect(b.params.seed == 31337)

        // Both continue identically (a fresh open starts its clock on the first frame).
        a.pauseClock()
        _ = ReverseTests.run(a, seconds: 10, from: now)
        _ = ReverseTests.run(b, seconds: 10, from: now)
        #expect(a.timeline.head.fingerprint == b.timeline.head.fingerprint)

        // A completed Enough clears it.
        b.enough()
        b.demoSpeed = 50
        var t = now + 10
        while b.mode == .unraveling { t += 0.1; _ = b.frame(now: t) }
        #expect(!store.hasStay)
        let c = BBSIFeedEngine(store: store, audio: false)
        #expect(!c.resumed)
    }

    /// Ry's TestFlight report: Stay, then Enough, and Bloodbook can't be played. The Enough used to end in
    /// `.closed` for good (black fade over the sky, no controls, touches ignored). Now a fresh sky plays on.
    @Test func stayThenEnoughPlaysOn() {
        let store = ReverseTests.tempStore()
        let e = BBSIFeedEngine(store: store, seed: 4242, audio: false)
        var closedCount = 0
        e.onClosed = { closedCount += 1 }
        var now = ReverseTests.run(e, seconds: 10)
        e.stay()
        #expect(store.hasStay)
        e.enough()
        e.demoSpeed = 50
        while e.mode == .unraveling { now += 0.1; _ = e.frame(now: now) }
        #expect(e.mode == .resting)
        // Rest hold (4 s) + fade (3 s), with room to spare.
        now = ReverseTests.run(e, seconds: BBSIFeedEngine.restHold + BBSIFeedEngine.fadeOut + 1, from: now, dt: 0.1)
        #expect(closedCount == 1)
        #expect(e.mode == .forward)
        // A new session, like a fresh visit: camera and ink back at the start.
        #expect(e.living.zoomTarget == 1 && e.living.intensityTarget == LivingArtLook.baseIntensity)
        // The new world rises out of the black instead of cutting in.
        #expect(e.closeFade < 1)
        #expect(!e.stayed && !e.resumed)
        #expect(!store.hasStay)
        #expect(e.depth == 0)
        #expect(e.params.seed != 4242)

        // The new sky plays: time moves, touches log, Deeper, Stay and Enough all work again.
        now = ReverseTests.run(e, seconds: 2, from: now)
        #expect(e.closeFade == 0)
        #expect(e.seconds > 1)
        let events = e.timeline.events.count
        e.touch(u: 0.5, v: 0.5, aspect: 0.46)
        #expect(e.timeline.events.count == events + 1)
        #expect(e.deeper())
        #expect(e.depth == 1)
        e.stay()
        #expect(e.stayed && store.hasStay)
        e.enough()
        #expect(e.mode == .unraveling)
    }

    @Test func freshSessionsAreNew() {
        let store = ReverseTests.tempStore()
        let a = BBSIFeedEngine(store: store, audio: false)
        let b = BBSIFeedEngine(store: store, audio: false)
        #expect(a.params.seed != b.params.seed)
    }

    @Test func savedSizeIsCompact() throws {
        let store = ReverseTests.tempStore()
        let e = BBSIFeedEngine(store: store, seed: 5, audio: false)
        _ = ReverseTests.run(e, seconds: 120, dt: 0.1)
        e.stay()
        let size = try FileManager.default.attributesOfItem(atPath: store.url.path)[.size] as? Int ?? 0
        print("BBSI stay file for 2 min session: \(size) bytes")
        #expect(size > 0 && size < 200_000)
    }
}

@MainActor
struct AudioTests {
    static func render(_ v: BBSIVoice, seconds: Double, sr: Double = 48_000) -> [Float] {
        var out: [Float] = []
        let n = 512
        var l = [Float](repeating: 0, count: n)
        for _ in 0..<Int(seconds * sr) / n {
            l.withUnsafeMutableBufferPointer { v.render(left: $0.baseAddress!, right: nil, frames: n, sampleRate: sr) }
            out += l
        }
        return out
    }

    static func rms(_ x: ArraySlice<Float>) -> Float {
        (x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))).squareRoot()
    }

    @Test func voiceIsDeterministicPerSeed() {
        let p = BBSIParams.make(seed: 9)
        let a = BBSIVoice(params: p, restore: nil), b = BBSIVoice(params: p, restore: nil)
        for v in [a, b] { v.set { $0.master = 0.8 } }
        #expect(Self.render(a, seconds: 1) == Self.render(b, seconds: 1))
    }

    @Test func enoughResolvesToSilence() {
        let v = BBSIVoice(params: .make(seed: 3), restore: nil)
        v.set { $0.master = 0.8 }
        let loud = Self.render(v, seconds: 2)
        v.set { $0.unravel = 1; $0.rate = 0 }
        let quiet = Self.render(v, seconds: 2)
        #expect(Self.rms(loud[48_000...]) > 0.01)
        #expect(Self.rms(quiet[72_000...]) < 1e-4)
    }

    @Test func cuesAreDistinct() {
        let s = BBSICue.stay.samples(sampleRate: 48_000, root: 52)
        let e = BBSICue.enough.samples(sampleRate: 48_000, root: 52)
        #expect(s.count != e.count)
        // Stay attacks immediately; Enough swells in.
        #expect(Self.rms(s[0..<4800]) > Self.rms(e[0..<4800]) * 4)
    }

    @Test func stemsAreOptionalAndSeeded() throws {
        #expect(BBSIStemManifest.load(from: .main).stems.isEmpty)
        let m = BBSIStemManifest(version: 1, stems: (0..<6).map {
            BBSIStem(id: "s\($0)", file: "s\($0).caf", role: $0 < 2 ? .bed : ($0 < 5 ? .texture : .pulse))
        })
        #expect(m.pick(seed: 1) == m.pick(seed: 1))
        #expect(m.pick(seed: 1).count == 4)
        let fmt = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let b = try #require(AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 100))
        b.frameLength = 100
        for c in 0..<2 { for i in 0..<100 { b.floatChannelData![c][i] = Float(i) } }
        let r = try #require(BBSIStemDSP.reversed(b))
        #expect(r.floatChannelData![0][0] == 99 && r.floatChannelData![1][99] == 0)
        let back = try #require(BBSIStemDSP.reversed(r))
        #expect(back.floatChannelData![0][42] == 42)
    }

    @Test func audioStateRoundTrips() {
        let p = BBSIParams.make(seed: 12)
        let a = BBSIVoice(params: p, restore: nil)
        a.set { $0.master = 0.8 }
        _ = Self.render(a, seconds: 1)
        let snap = a.snapshot
        let b = BBSIVoice(params: p, restore: snap)
        b.set { $0.master = 0.8; $0.simTime = snap.simTime }
        #expect(b.snapshot == snap)
    }
}
