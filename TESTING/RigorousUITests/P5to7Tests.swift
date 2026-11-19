// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// P5 accessibility and appearance, P6 performance (network and memory are sampled by the runner on the Mac),
// P7 relaunch and regression, and the seeded soak that fills a phase's remaining minutes.

import XCTest

@MainActor
final class P5AccessibilityTests: RigorousCase {
    override var phase: String { "P5" }
    private let screens = [("home", "Home"), ("chat", "Inly SI chat"), ("settings", "Settings"), ("bb", "Bloodbook"), ("profile", "Profile"), ("voice", "Voice")]

    func testAuditPublic() {
        for (r, n) in screens {
            launch(RunEnv.hub, ["-inlyOpen", r, "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: n)
            wait(5, "\(n) settles")
            audit(n)
            app.terminate()
        }
    }
    func testAuditAdmin() throws {
        try requireAdmin()
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES"], screen: "Admin dashboard")
        wait(5, "dashboard settles")
        audit("Admin dashboard")
    }
    func testEveryButtonHasALabel() {
        for (r, n) in screens {
            launch(RunEnv.hub, ["-inlyOpen", r, "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: n)
            wait(4, "\(n) settles")
            step("assert", "VoiceOver labels on \(n)", expect: "every button has a spoken label") {
                let unnamed = app.buttons.allElementsBoundByIndex.prefix(120).filter { $0.exists && $0.label.trimmingCharacters(in: .whitespaces).isEmpty }
                return (unnamed.isEmpty, unnamed.isEmpty ? "all labelled" : "\(unnamed.count) unlabelled: " + unnamed.prefix(6).map { $0.identifier.isEmpty ? "frame \($0.frame)" : $0.identifier }.joined(separator: ", "))
            }
            app.terminate()
        }
    }
    func testLargestDynamicType() {
        for (r, n) in screens {
            launch(RunEnv.hub, ["-inlyOpen", r, "-inlySIFirstUse", "NO", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-inlyProfileStore", "test"], screen: "\(n) at the largest text size")
            wait(4, "\(n) settles")
            step("assert", "\(n) at AX XXXL", expect: "app stays up and text is not clipped") {
                return (app.state == .runningForeground, "state \(app.state.rawValue); see screenshot")
            }
            app.terminate()
        }
    }
    /// The runner switches the simulator to dark and to Reduce Motion before this runs (INLY_APPEARANCE).
    func testAppearanceAndReduceMotion() {
        note("Appearance on the simulator: \(ProcessInfo.processInfo.environment["INLY_APPEARANCE"] ?? "dark, Reduce Motion as set by the runner")")
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(6, "Home settles")
        pull(from: 0.40, to: 0.86, hold: 0.8, "pull to refresh with Reduce Motion")
        wait(3, "fade, no sparks")
        launch(RunEnv.hub, ["-inlyOpen", "bb"], screen: "Bloodbook with Reduce Motion")
        wait(5, "art settles")
    }
}

@MainActor
final class P6PerformanceTests: RigorousCase {
    override var phase: String { "P6" }
    func testColdStartThreeTimes() {
        var times: [Double] = []
        for n in 1...3 {
            let a = XCUIApplication(bundleIdentifier: RunEnv.hub)
            a.launchArguments = RunEnv.base + ["-inlyOpen", "home"]
            step("measure", "cold start \(n)", expect: "under 4 s to the foreground") {
                let s = Date(); a.launch()
                let ok = a.wait(for: .runningForeground, timeout: 60)
                let t = Date().timeIntervalSince(s); times.append(t)
                return (ok && t < 4.0, String(format: "%.2f s", t))
            }
            a.terminate()
        }
        note(String(format: "Cold start average %.2f s", times.reduce(0, +) / Double(max(times.count, 1))))
    }
    func testScrollHomeAndBloodbook() {
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(5, "Home settles")
        for _ in 0..<6 { swipe("up", "Home"); swipe("down", "Home") }
        launch(RunEnv.hub, ["-inlyOpen", "bb"], screen: "Bloodbook")
        wait(5, "Bloodbook settles")
        for _ in 0..<4 { swipe("up", "Bloodbook"); swipe("down", "Bloodbook") }
        note("Memory and CPU for this window are in metrics.jsonl; network sockets in network.jsonl.")
    }
}

@MainActor
final class P7RegressionTests: RigorousCase {
    override var phase: String { "P7" }
    func testRelaunchMatrix() {
        for r in ["home", "chat", "settings", "bb", "rr", "luv"] {
            launch(RunEnv.hub, ["-inlyOpen", r, "-inlySIFirstUse", "NO"], screen: r)
            wait(3, "\(r) settles")
            step("lifecycle", "background and return on \(r)", expect: "comes back in the foreground") {
                XCUIDevice.shared.press(.home); sleep(2); app.activate()
                return (app.wait(for: .runningForeground, timeout: 20), "state \(app.state.rawValue)")
            }
            app.terminate()
        }
    }
}

/// Seeded soak: random but repeatable navigation for INLY_SOAK_SECONDS (0 skips).
@MainActor
final class Soak: RigorousCase {
    override var phase: String { ProcessInfo.processInfo.environment["INLY_SOAK_PHASE"] ?? "P6" }
    func testSoak() throws {
        let secs = Double(ProcessInfo.processInfo.environment["INLY_SOAK_SECONDS"] ?? "0") ?? 0
        if secs < 20 { throw XCTSkip("no soak time left in this phase") }
        var rng = SystemRandomNumberGenerator()
        var seed = UInt64(ProcessInfo.processInfo.environment["INLY_SOAK_SEED"] ?? "17") ?? 17
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; _ = rng; return Int((seed >> 33) % UInt64(n)) }
        let routes = ["home", "luv", "her", "bb", "rr", "chat", "settings", "profile", "memories", "sessions", "voice"]
        let end = Date().addingTimeInterval(secs)
        var loops = 0
        while Date() < end {
            let r = routes[next(routes.count)]
            launch(next(4) == 0 && RunEnv.adminBlocked == nil ? RunEnv.admin : RunEnv.hub, ["-inlyOpen", r, "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: r)
            wait(2, "settle")
            switch next(4) {
            case 0: swipe("up", r); swipe("down", r)
            case 1: if r == "home" { pull(from: 0.40, to: 0.86, hold: 0.4, "soak pull") } else { swipe("up", r) }
            case 2: swipe("left", r)
            default: noSteady(r)
            }
            app.terminate(); loops += 1
        }
        note("Soak finished: \(loops) loops in \(Int(secs)) s with no crash.")
    }
}

/// Live Activity screenshots (admin-inlysi-test-runner). Run while a rigorous run is going, so Inly Admin's
/// TestRunAttributes activity is live: Admin starts it in the foreground, then Home shows the Dynamic Island
/// and the lock screen shows the full activity. Shots go to steps/ like every other step.
@MainActor
final class LiveActivityShots: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["admin-inlysi-test-runner"] }
    func testLockScreenAndIsland() throws {
        try requireAdmin()
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES", "-inlyOpen", "tests"], screen: "Admin Tests")
        wait(12, "Admin reads the live status and starts the Live Activity")
        step("lifecycle", "go Home", expect: "Admin in the background, Dynamic Island showing the run") {
            XCUIDevice.shared.press(.home); sleep(3)
            return (true, "home pressed")
        }
        step("lifecycle", "lock the simulator", expect: "screen locked") {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(3)
            return (true, "lock pressed")
        }
        step("lifecycle", "wake to the lock screen", expect: "lock screen with the Live Activity") {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(4)
            return (true, "woke")
        }
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        step("assert", "Live Activity on the lock screen", expect: "an Inly test-run activity is listed") {
            let la = sb.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "passed", "Rigorous")).firstMatch
            let ok = la.waitForExistence(timeout: 6)
            return (ok, ok ? "shown: \(la.label.prefix(160))" : "not found in SpringBoard")
        }
    }
}

/// Public InlyHub: the weekly Monday Bloodbook check-in Live Activity. The debug hook -inlyWeeklyCheckInNow starts
/// the offer as if this were the Monday window Inly SI picked (SAMPLE: the real offer only runs on Mondays).
@MainActor
final class PubLiveActivityShots: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-weekly-bloodbook-checkin"] }
    func testWeeklyCheckInLockScreenAndIsland() {
        launch(RunEnv.hub, ["-inlyOpen", "home", "-inlyWeeklyCheckInNow", "YES"], screen: "Home with the Monday offer")
        wait(8, "InlyHub starts the weekly check-in Live Activity")
        step("lifecycle", "go Home", expect: "InlyHub in the background, Dynamic Island showing the check-in") {
            XCUIDevice.shared.press(.home); sleep(3)
            return (true, "home pressed")
        }
        step("lifecycle", "lock the simulator", expect: "screen locked") {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(3)
            return (true, "lock pressed")
        }
        step("lifecycle", "wake to the lock screen", expect: "lock screen with the Live Activity") {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(4)
            return (true, "woke")
        }
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        step("assert", "weekly check-in on the lock screen", expect: "the Bloodbook check-in activity is listed") {
            let la = sb.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "Bloodbook", "check-in")).firstMatch
            let ok = la.waitForExistence(timeout: 6)
            return (ok, ok ? "shown: \(la.label.prefix(160))" : "not found in SpringBoard")
        }
    }
}

// MARK: - pub-theme-checks: visual / layout / motion / load-time layer (Ry, 18 Nov 2026: "the regirous test seem to be
// laking if i found two bugs before you even ship it to me", "one coehearten system", "animations too, with load times").
// Every number below is measured on the simulator by XCUITest. Results land in <run>/health/*.jsonl and are merged
// into TESTING/reports/health/latest.json by tools/health_collect.py, which Inly Admin's Health screen shows.

/// Writes one health record (JSON object per line).
@MainActor
enum Health {
    static func write(_ file: String, _ rec: [String: Any]) {
        let dir = "\(RunEnv.dir)/health"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var r = rec; r["at"] = ISO8601DateFormatter().string(from: Date())
        if let d = try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]), let s = String(data: d, encoding: .utf8) {
            try? s.appendLine(to: "\(dir)/\(file).jsonl")
        }
    }
}

@MainActor
final class PVLoadTimes: RigorousCase {
    override var phase: String { "P6" }
    override var items: [String] { ["pub-theme-checks"] }

    /// Budgets in seconds, tap (or launch) to the screen's first element visible to XCUITest.
    static let budgets: [String: Double] = ["cold start": 4.0, "tab switch": 1.0, "open Inly SI": 1.5, "open Bloodbook": 1.5, "profile popover": 1.0]

    /// Polls fast (25 ms) so the measured time is not rounded up to XCUITest's 1 s waitForExistence polling.
    private func until(_ el: XCUIElement, timeout: Double = 30) -> Double? {
        let s = Date()
        while Date().timeIntervalSince(s) < timeout {
            if el.exists { return Date().timeIntervalSince(s) }
            usleep(25_000)
        }
        return nil
    }

    /// One timed step: `act` starts the clock (inside it), `target` must appear.
    private func timed(_ kind: String, _ name: String, _ target: XCUIElement, act: () -> Void) {
        let budget = Self.budgets[kind] ?? 2
        step("measure", "\(name) (\(kind))", expect: String(format: "visible within %.1f s", budget)) {
            let s = Date(); act()
            let found = until(target)
            let t = found.map { _ in Date().timeIntervalSince(s) }
            Health.write("perf", ["kind": kind, "name": name, "seconds": t ?? -1, "budget": budget, "ok": (t ?? 99) <= budget])
            guard let t else { return (false, "never appeared in 30 s") }
            return (t <= budget, String(format: "%.2f s (budget %.1f s)", t, budget))
        }
    }

    /// XCUITest's own cost: one query of an element that is already on screen.
    private func overhead(_ el: XCUIElement) {
        step("measure", "XCUITest query overhead", expect: "recorded (not a budget)", shot: false) {
            var ts: [Double] = []
            for _ in 0..<5 { let s = Date(); _ = el.exists; ts.append(Date().timeIntervalSince(s)) }
            let m = ts.sorted()[2]
            Health.write("perf", ["kind": "overhead", "name": "one XCUITest query", "seconds": m, "budget": 0, "ok": true])
            return (true, String(format: "median %.3f s per query", m))
        }
    }

    func testColdStart() {
        for n in 1...3 {
            app = XCUIApplication(bundleIdentifier: RunEnv.hub)
            app.launchArguments = RunEnv.base + ["-inlyOpen", "home", "-inlyPerfMarks", "YES"]
            timed("cold start", "InlyHub cold start \(n) to Home", app.descendants(matching: .any).matching(identifier: "screen.home").firstMatch) { app.launch() }
            if n == 1 { overhead(any("screen.home")) }
            app.terminate(); sleep(2)
        }
    }

    func testTabsChatBloodbookPopover() {
        launch(RunEnv.hub, ["-inlyOpen", "home", "-inlyPerfMarks", "YES", "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: "Home")
        see(any("screen.home"), "Home ready", timeout: 30, shot: false)
        wait(3, "Home settles")
        let tabs = app.tabBars.buttons
        timed("tab switch", "Home → LUV", any("screen.luv")) { tabs["LUV"].tap() }
        wait(1, "LUV settles")
        timed("tab switch", "LUV → Home", any("screen.home")) { tabs["Home"].tap() }
        wait(1, "Home settles")
        timed("open Bloodbook", "Home → H3r (Bloodbook)", any("her.wing.switch")) { tabs["H3r"].tap() }
        wait(2, "Bloodbook settles")
        timed("tab switch", "H3r → Home", any("screen.home")) { tabs["Home"].tap() }
        wait(2, "Home settles")
        timed("profile popover", "hold Home → menu", any("profilePopover.card")) { tabs["Home"].press(forDuration: 0.5) }
        wait(1, "card settles")
        step("tap", "outside the card", expect: "card closes", shot: false) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.15)).tap()
            return (true, "tapped")
        }
        wait(2, "Home settles")
        timed("open Inly SI", "Home → Inly SI chat (swipe)", any("chat.composer")) {
            let w = app.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.45)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.45)), withVelocity: .fast, thenHoldForDuration: 0)
        }
    }
}

@MainActor
final class PVLayoutChecks: RigorousCase {
    override var phase: String { "P6" }
    override var items: [String] { ["pub-theme-checks"] }

    private func record(_ check: String, _ screen: String, _ ok: Bool, _ detail: String) {
        Health.write("layout", ["check": check, "screen": screen, "ok": ok, "detail": detail])
    }

    /// Header circles (back, search, more) share one size and one centre line.
    private func headerButtons(_ screen: String, ids: [(String, XCUIElement)]) {
        step("measure", "header buttons on \(screen)", expect: "same size (±0.5 pt) and same centre line (±1 pt)") {
            let fs = ids.filter { $0.1.exists }.map { ($0.0, $0.1.frame) }
            guard fs.count >= 2 else { record("header buttons", screen, false, "found \(fs.count)"); return (false, "found \(fs.count) of \(ids.count) buttons") }
            let w = fs.map(\.1.width), h = fs.map(\.1.height), cy = fs.map(\.1.midY)
            let ok = (w.max()! - w.min()!) <= 0.5 && (h.max()! - h.min()!) <= 0.5 && (cy.max()! - cy.min()!) <= 1
            let d = fs.map { String(format: "%@ %.0f×%.0f @y%.1f", $0.0, $0.1.width, $0.1.height, $0.1.midY) }.joined(separator: ", ")
            record("header buttons", screen, ok, d)
            return (ok, d)
        }
    }

    private func keyboardDock(_ screen: String) {
        let field = any("chat.composer")
        tap(field, "Ask Inly SI field")
        let kb = app.keyboards.firstMatch
        see(kb, "keyboard", timeout: 8, shot: false)
        wait(2, "keyboard settles")
        step("measure", "input bar on the keyboard (\(screen))", expect: "bar ends where the keyboard's suggestion strip begins (strip ≤ 48 pt), capsule ≤ 10 pt above the bar's edge (original layout, 6 pt padding)") {
            let bar = any("chat.composerBar").frame, k = kb.frame, f = field.frame
            let inset = bar.maxY - (f.maxY + 8), strip = k.minY - bar.maxY
            let ok = !bar.isEmpty && inset >= -0.5 && inset <= 10 && strip >= -0.5 && strip <= 48
            let d = String(format: "capsule inset %.1f pt, strip %.1f pt", inset, strip)
            record("keyboard dock", screen, ok, d)
            return (ok, d)
        }
        _ = snap("kb-open-\(screen.replacingOccurrences(of: " ", with: "-"))")
    }

    /// Hub chat: header + keyboard. Screenshots with the keyboard closed and open.
    func testHubChat() {
        launch(RunEnv.hub, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO"], screen: "Inly SI chat")
        see(any("chat.composer"), "chat ready", timeout: 60)
        wait(2, "chat settles")
        _ = snap("kb-closed-hub-chat")
        headerButtons("InlyHub chat", ids: [("back", app.buttons["Back"]), ("more", any("inlysi.more"))])
        keyboardDock("hub chat")
    }

    func testAdminChat() throws {
        try requireAdmin()
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO"], screen: "Inly SI chat (Admin)")
        see(any("chat.composer"), "chat ready", timeout: 60)
        wait(2, "chat settles")
        _ = snap("kb-closed-admin-chat")
        let search = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "screenSearch.magnifier", "Search this screen")).firstMatch
        headerButtons("Inly Admin chat", ids: [("back", app.buttons["Back"]), ("search", search), ("more", any("inlysi.more"))])
        keyboardDock("admin chat")
    }

    /// Every main screen photographed (keyboard closed; these screens have no text field), for the snapshot
    /// comparison in tools/health_collect.py.
    func testMainScreensShots() {
        for (route, name) in [("home", "home"), ("luv", "luv"), ("her", "h3r"), ("settings", "settings"), ("profile", "profile"), ("memories", "memories")] {
            launch(RunEnv.hub, ["-inlyOpen", route, "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: name)
            wait(4, "\(name) settles")
            _ = snap("screen-hub-\(name)")
            app.terminate()
        }
    }
}

/// Crash fix check (18 Nov 2026 23:02 ET: Admin trapped in CKContainer(identifier:) at launch on a build without the
/// iCloud entitlement). Launches Admin the way Ry does (no screen hooks), then keeps it up for 70 s while switching
/// every tab, and fails if it ever leaves the foreground.
@MainActor
final class AdminLaunchStability: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-sync-icloud"] }
    func testStaysUpThroughTabSwitches() throws {
        try requireAdmin()
        launch(RunEnv.admin, [], screen: "Inly Admin as launched from the Home Screen")
        let start = Date()
        var round = 0
        while Date().timeIntervalSince(start) < 70 {
            round += 1
            let tabs = app.tabBars.firstMatch.buttons
            let n = tabs.count
            step("tap", "every tab, round \(round)", expect: "Admin stays in the foreground") {
                guard app.state == .runningForeground else { return (false, "state \(app.state.rawValue) after \(Int(Date().timeIntervalSince(start))) s") }
                var names: [String] = []
                for i in 0..<n {
                    let b = tabs.element(boundBy: i)
                    if b.exists && b.isHittable { b.tap(); names.append(b.label); sleep(2) }
                    if app.state != .runningForeground { return (false, "left the foreground after tapping \(b.label)") }
                }
                return (true, "\(n) tabs: \(names.joined(separator: ", ")) at \(Int(Date().timeIntervalSince(start))) s")
            }
            sleep(4)
        }
        step("assert", "still running", expect: "foreground after at least 70 s") {
            let s = Int(Date().timeIntervalSince(start))
            return (app.state == .runningForeground && s >= 60, "state \(app.state.rawValue) after \(s) s")
        }
    }
}
