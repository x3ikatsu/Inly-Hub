// Bloodbook invisible pins: first-pin threshold range, Stay hidden save/resume, body persistence, proximity curve.
import Foundation
import Testing
@testable import BBSI

struct HuntTests {
    private func store(_ name: String = #function) -> BBSIHuntStore {
        let suite = "bbsi.hunt.tests." + name
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return BBSIHuntStore(defaults: d)
    }

    @Test func thresholdAlwaysIn67to186() {
        var seen = Set<Int>()
        for s in 1...5000 {
            let t = BBSIHuntRules.firstPinThreshold(playerSeed: UInt64(s) &* 0x2545_F491_4F6C_DD1D)
            #expect((67...186).contains(t))
            seen.insert(t)
        }
        #expect(seen.contains(67) && seen.contains(186))
        #expect(seen.count > 100)
        #expect(BBSIHuntRules.firstPinThreshold(playerSeed: 42) == BBSIHuntRules.firstPinThreshold(playerSeed: 42))
    }

    @Test func noFirstPinBeforeThresholdAndFoundAtIt() {
        let st = store()
        let h = BBSIHunt(store: st, sessionSeed: 7)
        let t = st.firstPinThreshold
        var found = 0
        h.onFind = { _ in found += 1 }
        for d in 1...186 {
            h.noteDeeper(depth: d)
            // Stare straight at a pin every frame: still no book before the threshold.
            for _ in 0..<10 { h.tick(dt: 1.0 / 60, forward: h.pins[0].direction, depth: d) }
            if d < t { #expect(found == 0 && !st.bodyUnlocked) }
            if d == t { #expect(found == 1 && h.bookOpen && st.bodyUnlocked) }
        }
        #expect(found >= 1)
    }

    @Test func debugOverrideMakesFirstPinQuick() {
        let st = store()
        st.thresholdOverride = 3
        let h = BBSIHunt(store: st, sessionSeed: 9)
        for d in 1...3 { h.noteDeeper(depth: d) }
        h.tick(dt: 1.0 / 60, forward: SIMD3(0, 0, 1), depth: 3)
        #expect(h.bookOpen && st.bodyUnlocked)
    }

    @Test func bodyIsPermanent() {
        let st = store()
        st.thresholdOverride = 1
        let h = BBSIHunt(store: st, sessionSeed: 1)
        h.noteDeeper(depth: 1)
        h.tick(dt: 0.016, forward: SIMD3(0, 0, 1), depth: 1)
        #expect(st.bodyUnlocked)
        h.newSession(seed: 2)
        st.thresholdOverride = nil
        #expect(BBSIHunt(store: st, sessionSeed: 3).bodyVisible)
        #expect(BBSIHuntStore(defaults: UserDefaults(suiteName: "bbsi.hunt.tests.bodyIsPermanent()")!).bodyUnlocked)
    }

    @Test func staySavesThenResumes() {
        let st = store()
        st.lifetimeDeepers = st.firstPinThreshold - 5   // close to the first pin, but not there
        let h = BBSIHunt(store: st, sessionSeed: 11)
        for _ in 0..<120 { h.tick(dt: 1.0 / 60, forward: h.pins[0].direction, depth: 4) }
        let before = h.live
        #expect(before > 0.5)
        #expect(h.stayPress() == .saved)
        #expect(st.staySave?.progress == before)
        // Look away: live drops.
        for _ in 0..<240 { h.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 4) }
        #expect(h.proximity < before)
        // A new launch reads the same save.
        let h2 = BBSIHunt(store: st, sessionSeed: 12)
        #expect(h2.stayPress() == .resumed)
        #expect(st.staySave == nil)
        #expect(h2.carry == min(before, BBSIHuntRules.preFirstCap))
        h2.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 0)
        #expect(h2.proximity > 0)
        // Carry never opens the book.
        for _ in 0..<600 { h2.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 0) }
        #expect(!h2.bookOpen)
        // Next press saves again.
        #expect(h2.stayPress() == .saved)
    }

    @Test func proximityCurve() {
        // Closeness: 1 dead on, 0 at the cone edge, monotonic.
        #expect(BBSIHuntRules.closeness(angle: 0) == 1)
        #expect(BBSIHuntRules.closeness(angle: BBSIHuntRules.cone) == 0)
        var last = 2.0
        for i in 0...50 {
            let c = BBSIHuntRules.closeness(angle: Double(i) / 50 * BBSIHuntRules.cone)
            #expect(c <= last)
            last = c
        }
        // Before the first pin: zero far from the threshold, capped below the book near it, 1 at it.
        #expect(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 10, threshold: 120, bodyUnlocked: false, depth: 10) == 0)
        #expect(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 119, threshold: 120, bodyUnlocked: false, depth: 10) <= BBSIHuntRules.preFirstCap)
        #expect(BBSIHunt.liveProximity(align: 0, lifetimeDeepers: 120, threshold: 120, bodyUnlocked: false, depth: 0) == 1)
        // After: only near-perfect alignment opens the book.
        #expect(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 500, threshold: 120, bodyUnlocked: true, depth: 10) >= BBSIHuntRules.open)
        #expect(BBSIHunt.liveProximity(align: 0.9, lifetimeDeepers: 500, threshold: 120, bodyUnlocked: true, depth: 10) < BBSIHuntRules.open)
        // Zoey's distance rises with proximity.
        #expect(BBSIHuntRules.zoeyTier(proximity: 0, depth: 0) == .none)
        #expect(BBSIHuntRules.zoeyTier(proximity: 0.2, depth: 0) == .far)
        #expect(BBSIHuntRules.zoeyTier(proximity: 0.5, depth: 0) == .close)
        #expect(BBSIHuntRules.zoeyTier(proximity: 0.8, depth: 0) == .superClose)
        #expect(BBSIHuntRules.zoeyTier(proximity: 0.95, depth: 0) == .inYourEar)
        #expect(BBSIHuntRules.zoeyTier(proximity: 0, depth: 40) == .none)
    }

    @Test func flashIsPhotosensitivitySafe() {
        for i in 0...100 {
            let p = Double(i) / 100
            #expect(BBSIHuntRules.flashHz(proximity: p, reduce: false) < 3)
            #expect(BBSIHuntRules.flashHz(proximity: p, reduce: true) <= 0.5)
            #expect(BBSIHuntRules.flashAmp(proximity: p, reduce: true) <= BBSIHuntRules.flashAmp(proximity: p, reduce: false))
        }
        #expect(BBSIHuntRules.flashAmp(proximity: 0.2, reduce: false) == 0)
    }

    @Test func pinsKeepMoving() {
        let h = BBSIHunt(store: store(), sessionSeed: 5)
        let a = h.pins.map(\.yaw)
        h.tick(dt: 0.1, forward: SIMD3(0, 0, 1), depth: 0)
        #expect(h.pins.map(\.yaw) != a)
        let b = h.pins
        h.noteDeeper(depth: 1)
        #expect(h.pins != b)
    }

    @Test func projectionMatchesRenderer() {
        let r = SIMD3<Float>(1, 0, 0), u = SIMD3<Float>(0, 1, 0), f = SIMD3<Float>(0, 0, 1)
        let c = BBSIHuntRules.project(f, right: r, up: u, forward: f, aspect: 0.46)!
        #expect(abs(c.x - 0.5) < 1e-5 && abs(c.y - 0.5) < 1e-5)
        #expect(BBSIHuntRules.project(-f, right: r, up: u, forward: f, aspect: 0.46) == nil)
        let up = BBSIHuntRules.project(SIMD3(0, 0.3, 1), right: r, up: u, forward: f, aspect: 0.46)!
        #expect(up.y < 0.5)
    }
}
