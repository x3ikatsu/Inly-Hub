// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Queued for the next full rigorous run (pub-work-focus). Move this file into TESTING/RigorousUITests/
// and add Item_pub_work_focus to the P4 class list in run-rigorous.sh after run 20261117-193123 finishes.
// Do not compile this into the current run: the Mac is under 4 GB and the runner is mid-write.

import XCTest

@MainActor
final class Item_pub_work_focus: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-work-focus"] }

    func testAfterHoursScreenHidesBloodbook() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyWorkFocus", "YES", "-inlyOpen", "workfocus"],
               screen: "H3r After hours (Work Focus on)")
        wait(5, "hub opens on the After hours screen")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "work-focus-after-hours")).firstMatch,
            "After hours screen", timeout: 20)
        see(app.staticTexts["After hours"], "After hours title", timeout: 10)
        see(app.staticTexts["Bloodbook will be here when Work Focus ends."], "waiting copy", timeout: 10)
        notSee(app.buttons["Stay"], "Bloodbook Stay stays hidden", shot: false)
        notSee(app.buttons["Deeper"], "Bloodbook Deeper stays hidden", shot: false)
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(copy.localizedCaseInsensitiveContains("steady"), "user copy must not say steady")
        _ = snap("work-focus-after-hours")
    }

    func testTalkToInlySIOpensChat() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyWorkFocus", "YES", "-inlyOpen", "workfocus"],
               screen: "After hours, then Talk to Inly SI")
        wait(5, "After hours is up")
        let talk = app.buttons["work-focus-talk"]
        see(talk, "Talk to Inly SI", timeout: 15)
        tap(talk, "Talk to Inly SI")
        wait(4, "chat opens")
        _ = snap("work-focus-talk-chat")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(copy.localizedCaseInsensitiveContains("steady"))
    }

    func testPrivacyStatusReadsOn() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyWorkFocus", "YES", "-inlyOpen", "settings"],
               screen: "Settings › Privacy with Work Focus on")
        wait(5, "settings opens")
        // Privacy is the first destination group; open it if the Work Focus row is not already visible.
        let status = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "work-focus-status")).firstMatch
        // Updated 18 Nov 2026 (stale test, run 20261117-231252): "Privacy" is a button row, not a static text, so the
        // old tap never happened; and the Work Focus section sits below the access list, so it needs a scroll.
        // The check itself is unchanged: the row must read "Work Focus is on".
        if !status.waitForExistence(timeout: 6) {
            let privacy = app.buttons["Privacy"].exists ? app.buttons["Privacy"] : app.staticTexts["Privacy"]
            tap(privacy, "Privacy row")
            wait(2, "Privacy page")
        }
        seeScrolling(status, "Work Focus status row", shot: false)
        step("assert", "Work Focus status On", expect: "row reads Work Focus is on") {
            let text = status.label + " " + ((status.value as? String) ?? "")
            let on = text.contains("Work Focus is on") || app.staticTexts["Work Focus is on"].exists
            return (on, on ? "reads on" : "row says: \(text)")
        }
        _ = snap("work-focus-settings-on")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertFalse(copy.localizedCaseInsensitiveContains("steady"))
        XCTAssertTrue(copy.contains("Add Inly to your Work Focus") || copy.contains("Work Focus is on"))
    }

    func testBloodbookReturnsWhenWorkFocusIsOff() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyWorkFocus", "NO", "-inlyOpen", "bb"],
               screen: "H3r Bloodbook with Work Focus off")
        wait(5, "Bloodbook opens")
        notSee(app.staticTexts["After hours"], "After hours is not shown when Work Focus is off", shot: false)
        _ = snap("work-focus-off-bloodbook")
    }
}
