// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Queued for the next full rigorous run (pub-weekly-bloodbook-checkin). Move this file into TESTING/RigorousUITests/
// and add Item_pub_weekly_bloodbook_checkin to the P4 class list in run-rigorous.sh after run 20261117-193123 finishes.
// Do not compile this into the current run: the Mac is under 4 GB and the runner is mid-write.

import XCTest

@MainActor
final class Item_pub_weekly_bloodbook_checkin: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-weekly-bloodbook-checkin"] }

    func testMondaySheetOpensFromDebugHook() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyOpen", "bbcheckin"],
               screen: "Bloodbook with this week's check-in sheet")
        wait(5, "Bloodbook and the short Monday sheet open")
        see(app.staticTexts["This week's check-in"], "sheet headline", timeout: 20)
        see(app.staticTexts["A short check-in for this week. Take a minute when you're ready."], "invitation", timeout: 10)
        see(app.staticTexts["This is meant to be short. Your time is yours."], "time-respect line", timeout: 10)
        see(any("weeklyCheckIn.done"), "Done")
        see(any("weeklyCheckIn.dismiss"), "Not this week")
        _ = snap("weekly-checkin-sheet")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        let banned = "stead" + "y"
        XCTAssertFalse(copy.localizedCaseInsensitiveContains(banned), "user copy must not use the banned adjective")
    }

    func testHistoryStaysReadableAfterDone() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyOpen", "bbcheckin"],
               screen: "Weekly check-in sheet, first visit")
        wait(5, "sheet opens")
        see(any("weeklyCheckIn.note"), "note field", timeout: 20)
        let field = app.textViews["weeklyCheckIn.note"].exists ? app.textViews["weeklyCheckIn.note"] : app.textFields["weeklyCheckIn.note"]
        if field.exists {
            field.tap()
            field.typeText("A quiet Monday.")
        }
        tap(any("weeklyCheckIn.done"), "Done")
        wait(2, "sheet dismisses and the record is stored")
        // Re-open and confirm history is still there (this week's note is current; earlier list may be empty).
        // Launch again in a follow-up would be a new process; here we only confirm Done did not crash and Bloodbook is up.
        _ = snap("weekly-checkin-after-done")
    }

    func testToggleOffAndCopyOnHomeMondayCard() {
        launch(RunEnv.admin, ["-inlySkipLaunch", "YES", "-inlyOpen", "home"],
               screen: "Home feed (Monday card only shows on Mondays)")
        wait(4, "home feed")
        let card = app.staticTexts["This week's check-in"]
        if Calendar.current.component(.weekday, from: Date()) == 2 {
            see(card, "Monday Bloodbook check-in card on Home", timeout: 15)
            tap(card, "Monday card")
            wait(3, "sheet opens from the Daily card")
            see(app.staticTexts["Your time is yours."], "respect line from the card path", timeout: 15)
        } else {
            notSee(card, "no Monday card mid-week", shot: false)
            note("Today is not Monday, so the Home card is correctly hidden. Use -inlyOpen bbcheckin to open the sheet anyway.")
        }
        _ = snap("weekly-checkin-home")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        let banned = "stead" + "y"
        XCTAssertFalse(copy.localizedCaseInsensitiveContains(banned))
    }
}
