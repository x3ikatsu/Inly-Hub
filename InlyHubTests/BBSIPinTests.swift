// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public pin hunt: pins reshuffle from the new session seed after Enough; Admin's off switch leaves them put.

import XCTest
@testable import InlyHub

nonisolated final class BBSIPinTests: XCTestCase {
    private let at = Date(timeIntervalSince1970: 0)

    @MainActor private func run(_ e: BBSIFeedEngine, seconds: Double, from start: Double = 0, dt: Double = 1.0 / 60) -> Double {
        var now = start
        let end = start + seconds
        while now < end {
            now += dt
            _ = e.frame(now: now)
        }
        return now
    }

    @MainActor private func finish(_ e: BBSIFeedEngine, until mode: BBSIFeedEngine.Mode, from start: Double) -> Double {
        e.enough()
        e.demoSpeed = 50
        var now = start
        var guardCount = 0
        while e.mode != mode, guardCount < 200_000 {
            now += 0.1
            _ = e.frame(now: now)
            guardCount += 1
        }
        return now
    }

    @MainActor private func tempStore() -> BBSIStore {
        BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-pin-\(UUID().uuidString)"))
    }

    @MainActor func testSameSeedSamePinsAndCountChangesAcrossSeeds() {
        let a = BBSIPinWorld.build(seed: 271_058, at: at)
        let b = BBSIPinWorld.build(seed: 271_058, at: at)
        XCTAssertEqual(a.pins.map(\.position), b.pins.map(\.position))
        var counts = Set<Int>()
        for s in 1...200 { counts.insert(BBSIPinWorld.build(seed: UInt64(s), at: at).pins.count) }
        XCTAssertGreaterThanOrEqual(counts.count, 2)
        XCTAssertTrue(counts.isSubset(of: Set(4...6)))
    }

    @MainActor func testPublicEnoughReshufflesPinsFromNewSessionSeed() {
        let e = BBSIFeedEngine(store: tempStore(), seed: 4242, audio: false)
        XCTAssertTrue(e.playsOnAfterEnough)
        let before = e.pinWorld.pins.map(\.position)
        XCTAssertEqual(e.pinWorld.seed, 4242)
        var now = run(e, seconds: 2)
        _ = finish(e, until: .forward, from: now)
        XCTAssertEqual(e.mode, .forward)
        XCTAssertNotEqual(e.params.seed, 4242)
        XCTAssertEqual(e.pinWorld.seed, e.params.seed)
        XCTAssertNotEqual(e.pinWorld.pins.map(\.position), before)
        XCTAssertTrue(e.foundPins.isEmpty)
    }

    @MainActor func testAdminEnoughLeavesPinsUnchanged() {
        let e = BBSIFeedEngine(store: tempStore(), seed: 4242, audio: false)
        e.playsOnAfterEnough = false
        let before = e.pinWorld.pins.map(\.position)
        var now = run(e, seconds: 2)
        _ = finish(e, until: .closed, from: now)
        XCTAssertEqual(e.mode, .closed)
        XCTAssertEqual(e.params.seed, 4242)
        XCTAssertEqual(e.pinWorld.pins.map(\.position), before)
        XCTAssertEqual(e.pinWorld.seed, 4242)
    }
}
