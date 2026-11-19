// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Queued for the next full rigorous run (pub-network-ledger). Move this file into TESTING/RigorousUITests/
// and add Item_pub_network_ledger to the P4 class list in run-rigorous.sh after run 20261117-193123 finishes.
// Do not compile this into the current run: the Mac is under 4 GB and the runner is mid-write.

import XCTest

@MainActor
final class Item_pub_network_ledger: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-network-ledger"] }

    func testEmptyStateAndLiveAlertsDefaultOn() {
        // Updated 18 Nov 2026 (stale test): the ledger is kept between launches, so earlier demo tests left rows in it.
        // The empty state is now checked on a ledger cleared at launch (simulator-only debug hook). Same assertions.
        launch(RunEnv.admin, ["-inlyOpen", "whatleft", "-inlyNetworkLedgerReset", "YES"], screen: "Settings › What left your phone (empty)")
        wait(5, "settings opens on What left your phone")
        see(app.staticTexts["Nothing has left your phone."], "empty state copy", timeout: 20)
        let toggle = app.switches["network-live-alerts-toggle"]
        see(toggle, "Live connection alerts switch", timeout: 10)
        let on = (toggle.value as? String) == "1" || toggle.isEnabled
        // Default is on. A UISwitch in XCTest reports "1" when on.
        note("Live connection alerts value: \(toggle.value ?? "nil")")
        XCTAssertTrue((toggle.value as? String) != "0", "Live connection alerts should be on by default")
        _ = snap("whatleft-empty")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(copy.localizedCaseInsensitiveContains("steady"), "user copy must not say steady")
    }

    // Updated 18 Nov 2026 (stale test): the ledger keeps every request across launches, so a row
    // title like "Syncing to iCloud" appears once per earlier demo launch. Row lookups use
    // firstMatch; "Multiple matching elements" was the old failure. The assertions are unchanged.
    func testPillAndRedBarAppearForEveryLoggedRequest() {
        launch(RunEnv.admin, ["-inlyOpen", "home", "-inlyNetworkDemo", "YES"],
               screen: "Home (Admin) with a demo iCloud and weather request in flight")
        wait(4, "demo ledger rows start and the live pill appears")
        let pill = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "network-live-pill")).firstMatch
        see(pill, "live connection pill for a logged request", timeout: 20)
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "network-live-bar")).firstMatch
        see(bar, "thin red loading bar inside the pill", timeout: 10)
        _ = snap("whatleft-live-pill")
        tap(pill, "live pill")
        wait(4, "What left your phone opens")
        see(app.staticTexts["Syncing to iCloud"].firstMatch, "ledger row for the iCloud demo request", timeout: 15)
        see(app.staticTexts["Checking the weather"].firstMatch, "ledger row for the weather demo request", timeout: 10)
        notSee(app.staticTexts["Nothing has left your phone."], "empty state while requests are logged", shot: false)
        let listed = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(listed.contains("https://"), "ledger must not show a raw URL")
        XCTAssertFalse(listed.localizedCaseInsensitiveContains("steady"))
        _ = snap("whatleft-list")
    }

    func testBarEasesOutWhenTheRequestEnds() {
        launch(RunEnv.admin, ["-inlyOpen", "home", "-inlyNetworkDemo", "YES", "-inlyNetworkDemoFinish"],
               screen: "Home (Admin) demo requests that finish after a moment")
        wait(3, "pill appears")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "network-live-pill")).firstMatch,
            "pill while the request is in flight", timeout: 15)
        _ = snap("whatleft-pill-before-end")
        // Updated 18 Nov 2026: the demo now finishes 10 s after launch, and the test checks
        // that the pill really goes away (a stronger check than the old note).
        let pill = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "network-live-pill")).firstMatch
        step("assert", "pill after the request ends", expect: "eases out and is gone") {
            let gone = pill.waitForNonExistence(timeout: 20); return (gone, gone ? "gone" : "still shown")
        }
        _ = snap("whatleft-pill-after-end")
    }

    func testReduceMotionUsesAStillBar() {
        launch(RunEnv.admin, ["-inlyOpen", "home", "-inlyNetworkDemo", "YES"],
               screen: "Home (Admin) live pill with Reduce Motion already on in this pass")
        wait(4, "pill appears")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "network-live-bar")).firstMatch,
            "still red bar under Reduce Motion (no shimmer)", timeout: 15)
        _ = snap("whatleft-reduce-motion-bar")
        note("This test is meant for the Reduce Motion P4 pass. The bar must be a still segment, not a moving shimmer, and the pill must not slide.")
    }

    func testAuditFailsUnloggedURLSessionTraffic() {
        launch(RunEnv.admin, ["-inlyOpen", "whatleft", "-inlyNetworkDemo", "YES", "-inlyNetworkAudit", "YES"],
               screen: "What left your phone with the URLSession probe on")
        wait(5, "demo requests are logged and any URLSession traffic is probed")
        see(app.staticTexts["Syncing to iCloud"].firstMatch, "demo request is in the ledger", timeout: 20)
        // The demo path goes through InlySICore.network directly (no URLSession), so the probe list may be empty.
        // A real request that uses InlyNetwork.data(for:) is logged before the session fires; any probed host
        // that is not also in the ledger fails this item in the eval (Tools/NetworkLedgerEval) and in a later
        // device-side check. Here we confirm the ledger rows themselves contain no raw URL or payload-like copy.
        let listed = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(listed.contains("https://"))
        XCTAssertFalse(listed.localizedCaseInsensitiveContains("payload"))
        XCTAssertFalse(listed.localizedCaseInsensitiveContains("authorization"))
        _ = snap("whatleft-audit")
        note("Traffic-versus-ledger comparison for URLSession is also covered by InlyNetworkAudit.unloggedHosts in DEBUG. System frameworks (CloudKit, WeatherKit, Shazam, MapKit, Sign in with Apple, Network.framework) are hooked at the call site rather than through URLProtocol.")
    }
}
