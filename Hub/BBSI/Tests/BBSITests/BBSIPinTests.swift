import Foundation
import Testing
@testable import BBSI

@MainActor
struct PinHuntTests {
    private let at = Date(timeIntervalSince1970: 0)

    private func sig(_ w: BBSIPinWorld) -> [(String, Float, Float, Int, Double, Bool)] {
        w.pins.map { ($0.id, $0.position.x, $0.position.y, $0.layer, $0.report.reliability, $0.report.misleading) }
    }

    @Test func sameSeedSamePins() {
        let a = BBSIPinWorld.build(seed: 271_058, tension: 0.5, credulity: 0.3, at: at)
        let b = BBSIPinWorld.build(seed: 271_058, tension: 0.5, credulity: 0.3, at: at)
        #expect(sig(a) == sig(b))
        #expect(a.framing == b.framing && a.skySeed == b.skySeed)
    }

    @Test func differentSeedsReshuffleSpots() {
        let a = BBSIPinWorld.build(seed: 271_058, at: at)
        let b = BBSIPinWorld.build(seed: 271_059, at: at)
        #expect(a.pins.map(\.position) != b.pins.map(\.position))
        #expect(a.seed != b.seed)
    }

    @Test func countChangesAcrossSeeds() {
        var counts = Set<Int>()
        var foundPair: (UInt64, UInt64)?
        var first: (UInt64, Int)?
        for s in 1...400 {
            let n = BBSIPinWorld.build(seed: UInt64(s), at: at).pins.count
            counts.insert(n)
            #expect((4...6).contains(n))
            let layer1 = BBSIPinWorld.build(seed: UInt64(s), at: at).pins.filter { $0.layer == 1 }.count
            let layer2 = n - layer1
            #expect((2...3).contains(layer1) && (2...3).contains(layer2))
            if let f = first {
                if f.1 != n { foundPair = (f.0, UInt64(s)) }
            } else {
                first = (UInt64(s), n)
            }
        }
        #expect(counts.count >= 2)
        #expect(foundPair != nil)
    }

    @Test func reliabilityMixChangesWithSeedAndDepth() {
        var r1 = 0.0, r2 = 0.0, n1 = 0.0, n2 = 0.0, misLo = 0, misHi = 0
        for s in 1...400 {
            let w = BBSIPinWorld.build(seed: UInt64(s) &* 0x9E37, tension: 0.3, credulity: 0, at: at)
            for p in w.pins {
                if p.layer == 1 { r1 += p.report.reliability; n1 += 1 } else { r2 += p.report.reliability; n2 += 1 }
            }
            misLo += w.misleadingCount
            misHi += BBSIPinWorld.build(seed: UInt64(s) &* 0x9E37, tension: 0.3, credulity: 1, at: at).misleadingCount
        }
        #expect(n1 > 0 && n2 > 0)
        #expect(r2 / n2 < r1 / n1)
        #expect(misHi > misLo)
    }

    @Test func enginePinsFollowSessionSeed() {
        let e = BBSIFeedEngine(store: ReverseTests.tempStore(), seed: 4242, audio: false)
        #expect(e.params.seed == 4242)
        #expect(e.pinWorld.seed == 4242)
        #expect(sig(e.pinWorld) == sig(BBSIPinWorld.build(seed: 4242, night: false, at: e.pinWorld.pins.first?.report.at ?? at)))
        #expect((4...6).contains(e.pinWorld.pins.count))
        #expect(e.foundPins.isEmpty)
        #expect(e.visiblePins.isEmpty) // still at the surface
        #expect(e.deeper())
        #expect(e.visiblePins.count == e.pinWorld.pins.filter { $0.layer == 1 }.count)
        #expect(e.deeper())
        #expect(e.visiblePins.count == e.pinWorld.pins.count)
    }

    @Test func publicEnoughReshufflesPinsFromNewSessionSeed() {
        let store = ReverseTests.tempStore()
        let e = BBSIFeedEngine(store: store, seed: 4242, audio: false)
        #expect(e.playsOnAfterEnough)
        let before = e.pinWorld
        #expect(e.deeper())
        #expect(e.findPin(e.visiblePins[0]))
        #expect(!e.foundPins.isEmpty)
        var now = ReverseTests.run(e, seconds: 2)
        e.enough()
        e.demoSpeed = 50
        var guardCount = 0
        while e.mode != .forward, guardCount < 200_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        #expect(e.mode == .forward)
        #expect(e.params.seed != 4242)
        #expect(e.pinWorld.seed == e.params.seed)
        #expect(e.pinWorld.pins.map(\.position) != before.pins.map(\.position))
        #expect(e.foundPins.isEmpty)
        #expect(e.depth == 0)
        #expect(sig(e.pinWorld) == sig(BBSIPinWorld.build(seed: e.params.seed, night: false, at: e.pinWorld.pins.first?.report.at ?? at)))
    }

    @Test func adminEnoughLeavesPinsUnchanged() {
        // Admin keeps playsOnAfterEnough off, so Enough closes and the hunt is not rebuilt in place.
        let e = BBSIFeedEngine(store: ReverseTests.tempStore(), seed: 4242, audio: false)
        e.playsOnAfterEnough = false
        let before = e.pinWorld
        _ = e.deeper()
        _ = e.findPin(e.visiblePins[0])
        let found = e.foundPins
        var now = ReverseTests.run(e, seconds: 2)
        e.enough()
        e.demoSpeed = 50
        var guardCount = 0
        while e.mode != .closed, guardCount < 200_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        #expect(e.mode == .closed)
        #expect(e.params.seed == 4242)
        #expect(sig(e.pinWorld) == sig(before))
        #expect(e.foundPins == found)
        #expect(e.pinWorld.seed == 4242)
    }

    @Test func forcedFreshSessionSeedRebuildsExactWorld() {
        let e = BBSIFeedEngine(store: ReverseTests.tempStore(), seed: 11, audio: false)
        e.playsOnAfterEnough = false
        var now = ReverseTests.run(e, seconds: 1)
        e.enough()
        e.demoSpeed = 50
        var guardCount = 0
        while e.mode != .closed, guardCount < 200_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        e.beginFreshSession(seed: 99)
        #expect(e.params.seed == 99)
        #expect(e.pinWorld.seed == 99)
        #expect(e.foundPins.isEmpty)
        #expect(e.pinWorld.pins.map(\.position) == BBSIPinWorld.build(seed: 99, at: e.pinWorld.pins.first?.report.at ?? at).pins.map(\.position))
    }
}
