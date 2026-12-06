// Feed refresh (Ry t838u/t839u): HomePull's state machine and the haptic triggers it drives, on the Mac (no simulator).
// Haptics themselves can't be felt here or on the Simulator: these prove every trigger fires exactly once per event;
// the feel is an on-device check for Ry.
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation
import SwiftUI

@MainActor
enum HomePullChecks {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail())); if !ok { failures += 1 }
    }
    static func run() async -> Int {
        failures = 0
        let p = HomePull()
        // 1:1 tracking while the finger is down
        p.phase(interacting: true)
        var worst: CGFloat = 0
        for i in 0...71 { let y = CGFloat(i); p.track(overscroll: y, enabled: true); worst = max(worst, abs(p.flat - y / 72)) }
        check("pull drives the flatten 1:1 (flat == overscroll / 72 for 0..71 pt)", worst < 1e-9, "max error \(worst)")
        check("live while dragging (no animation lag)", p.live)
        check("no threshold tick below 72 pt", p.thresholdTick == 0, "\(p.thresholdTick)")
        p.track(overscroll: 72, enabled: true)
        check("threshold tick at 72 pt", p.thresholdTick == 1 && p.phase == .armed, "\(p.thresholdTick) \(p.phase)")
        for y in stride(from: 73, through: 140, by: 1) { p.track(overscroll: CGFloat(y), enabled: true) }
        check("one tick per crossing (no repeats while held past it)", p.thresholdTick == 1, "\(p.thresholdTick)")
        p.track(overscroll: 59, enabled: true)
        check("pulling back under 60 pt cancels the arm", p.phase == .pulling, "\(p.phase)")
        p.track(overscroll: 80, enabled: true)
        check("re-crossing ticks again", p.thresholdTick == 2, "\(p.thresholdTick)")
        p.phase(interacting: false)
        check("release past the threshold refreshes and fires the release haptic once", p.phase == .refreshing && p.fireTick == 1 && p.pulse, "\(p.phase) \(p.fireTick)")
        check("line holds flat while refreshing", p.flat == 1)
        p.phase(interacting: true); p.track(overscroll: 120, enabled: true); p.phase(interacting: false)
        check("pulls during a refresh are ignored (no extra haptic)", p.fireTick == 1 && p.thresholdTick == 2, "\(p.fireTick) \(p.thresholdTick)")
        p.tapRefresh()
        check("logo tap during a refresh is ignored", p.fireTick == 1)
        p.track(overscroll: 0, enabled: true)
        let t0 = Date()
        while p.phase != .idle && Date().timeIntervalSince(t0) < 4 { try? await Task.sleep(for: .milliseconds(10)) }
        let took = Date().timeIntervalSince(t0)
        check("refresh ends on its own: 0.90 s hold + 0.59 s spring-back, then idle (took \(String(format: "%.2f", took)) s)", p.phase == .idle && took > 1.4 && took < 1.8, "\(p.phase) \(took)")
        check("settle haptic once when the line is back in the cross", p.doneTick == 1, "\(p.doneTick)")
        // short pull: no haptics, folds back
        p.phase(interacting: true); for y in 0...50 { p.track(overscroll: CGFloat(y), enabled: true) }; p.phase(interacting: false)
        check("short pull (50 pt) folds back with no haptic", p.phase == .idle && p.thresholdTick == 2 && p.fireTick == 1, "\(p.phase)")
        p.track(overscroll: 0, enabled: true)
        // tap to refresh
        p.tapRefresh()
        check("logo tap at rest refreshes and fires the medium haptic", p.phase == .refreshing && p.fireTick == 2 && p.flat == 1, "\(p.phase) \(p.fireTick)")
        let t1 = Date()
        while p.phase != .idle && Date().timeIntervalSince(t1) < 4 { try? await Task.sleep(for: .milliseconds(10)) }
        check("tap refresh settles with the soft haptic", p.phase == .idle && p.doneTick == 2, "\(p.phase) \(p.doneTick)")
        // tap while the finger is down on the feed is ignored
        p.phase(interacting: true); p.tapRefresh()
        check("logo tap while dragging is ignored", p.fireTick == 2)
        p.phase(interacting: false)
        // disabled (another tab / sheet): resets, no haptics
        p.phase(interacting: true); p.track(overscroll: 100, enabled: false)
        check("pull off Home (disabled) never arms", p.phase == .idle && p.thresholdTick == 2)
        let want = ["threshold", "threshold", "fire", "done", "fire", "done"]
        check("haptics played in order, once each: \(p.haptics.played.joined(separator: " "))", p.haptics.played == want, "want \(want)")
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        return failures
    }
}

#if !INLY_XCTEST_HOST
@MainActor
@main
struct HomePullTests {
    static func main() async {
        let failures = await HomePullChecks.run()
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
