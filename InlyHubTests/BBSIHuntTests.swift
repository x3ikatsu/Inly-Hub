// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook invisible pins through the engine: first-pin threshold range, Stay's hidden save and resume, the body
// staying for good, and the proximity curve. Pure rules are also covered in Hub/BBSI/Tests/BBSITests/BBSIHuntTests.

import XCTest
@testable import InlyHub

nonisolated final class BBSIHuntTests: XCTestCase {
    @MainActor private func huntStore(_ name: String = #function) -> BBSIHuntStore {
        let suite = "inlyhub.bbhunt." + name
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return BBSIHuntStore(defaults: d)
    }

    @MainActor private func skyStore() -> BBSIStore {
        BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-hunt-\(UUID().uuidString)"))
    }

    @MainActor private func engine(_ hs: BBSIHuntStore, seed: UInt64 = 4242) -> BBSIFeedEngine {
        BBSIFeedEngine(store: skyStore(), huntStore: hs, seed: seed, audio: false)
    }

    @MainActor private func run(_ e: BBSIFeedEngine, frames: Int, from start: Double = 0) -> Double {
        var now = start
        for _ in 0..<frames { now += 1.0 / 60; _ = e.frame(now: now) }
        return now
    }

    @MainActor func testThresholdRange() {
        for s in 1...3000 {
            XCTAssertTrue((67...186).contains(BBSIHuntRules.firstPinThreshold(playerSeed: UInt64(s) &* 0x9E37_79B9)))
        }
        let hs = huntStore()
        XCTAssertEqual(hs.firstPinThreshold, hs.firstPinThreshold)   // stable per player
        XCTAssertTrue((67...186).contains(hs.firstPinThreshold))
    }

    @MainActor func testFirstPinComesAtThresholdThroughDeeper() {
        let hs = huntStore()
        let t = hs.firstPinThreshold
        let e = engine(hs)
        var now = 0.0
        for d in 1...t {
            e.deeper()
            now = run(e, frames: 3, from: now)
            if d < t { XCTAssertFalse(hs.bodyUnlocked, "no pin before Deeper \(t)") }
        }
        XCTAssertTrue(hs.bodyUnlocked)
        XCTAssertTrue(e.hunt.bookOpen)
        XCTAssertEqual(hs.lifetimeDeepers, t)
    }

    @MainActor func testStaySavesThenResumes() {
        let hs = huntStore()
        hs.lifetimeDeepers = hs.firstPinThreshold - 3
        let e = engine(hs)
        _ = run(e, frames: 90)
        e.stay()
        XCTAssertEqual(e.lastStay, .saved)
        XCTAssertNotNil(hs.staySave)
        e.stay()
        XCTAssertEqual(e.lastStay, .resumed)
        XCTAssertNil(hs.staySave)
        XCTAssertGreaterThan(e.hunt.carry, 0)
    }

    @MainActor func testBodyPersistsAcrossEnginesAndEnough() {
        let hs = huntStore()
        hs.thresholdOverride = 1
        let e = engine(hs)
        e.deeper()
        _ = run(e, frames: 2)
        XCTAssertTrue(e.hunt.bodyVisible)
        e.enough()
        XCTAssertFalse(e.hunt.bookOpen)
        hs.thresholdOverride = nil
        XCTAssertTrue(engine(hs, seed: 99).hunt.bodyVisible)
    }

    @MainActor func testProximityCurveAndTiers() {
        XCTAssertEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 0, threshold: 100, bodyUnlocked: false, depth: 0), 0)
        XCTAssertLessThanOrEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 99, threshold: 100, bodyUnlocked: false, depth: 9),
                                 BBSIHuntRules.preFirstCap)
        XCTAssertEqual(BBSIHunt.liveProximity(align: 0, lifetimeDeepers: 100, threshold: 100, bodyUnlocked: false, depth: 0), 1)
        XCTAssertLessThan(BBSIHunt.liveProximity(align: 0.9, lifetimeDeepers: 400, threshold: 100, bodyUnlocked: true, depth: 10),
                          BBSIHuntRules.open)
        let order: [BBSIZoeyTier] = [0.0, 0.2, 0.5, 0.8, 0.95].map { BBSIHuntRules.zoeyTier(proximity: $0, depth: 0) }
        XCTAssertEqual(order, [.none, .far, .close, .superClose, .inYourEar])
        for i in 0...100 { XCTAssertLessThan(BBSIHuntRules.flashHz(proximity: Double(i) / 100, reduce: false), 3) }
    }

    @MainActor func testOnlineIsOffAndSendsOnlyASquare() throws {
        XCTAssertFalse(BloodbookOnline.enabled)
        let a = BBOnlineSquare.from(latitude: 40.7128, longitude: -74.0060)
        let b = BBOnlineSquare.from(latitude: 40.7129, longitude: -74.0061)   // ~15 m away
        let far = BBOnlineSquare.from(latitude: 40.80, longitude: -74.0060)   // ~10 km north
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, far)
        let hello = BBOnlineHello(square: a, session: .fresh())
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hello)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["square", "session"])
        XCTAssertNotEqual(BBOnlineSessionID.fresh(), BBOnlineSessionID.fresh())
        XCTAssertEqual(BBPostReach.rings(for: .sameSquare), 0)
        XCTAssertGreaterThan(BBPostReach.rings(for: .confirmed(metres: 0.5)), BBPostReach.rings(for: .confirmed(metres: 5)))
        XCTAssertEqual(a.neighbourhood(rings: 1).count, 9)
    }
}
