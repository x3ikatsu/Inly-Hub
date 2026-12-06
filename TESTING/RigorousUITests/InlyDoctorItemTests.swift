// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Queued for the next full rigorous run (admin-inly-doctor). Move this file into TESTING/RigorousUITests/
// and add Item_admin_inly_doctor to the P4 class list in run-rigorous.sh after run 20261117-193123 finishes.
// Do not compile this into the current run: the Mac is under 4 GB and the runner is mid-write.

import XCTest

@MainActor
// Updated 18 Nov 2026 (stale test): the Doctor card and its open-at-launch hook live on the
// Admin dashboard, which only opens at launch with -inlyAdminPipe YES. These launches
// never passed it, so they landed on Home. With the dashboard underneath, "Inly Doctor"
// also matches the dashboard row (its headline too), so every text lookup uses firstMatch. The assertions are unchanged.
final class Item_admin_inly_doctor: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["admin-inly-doctor"] }

    func testMixedDemoOpensWithAFixAndNeverSaysTheBannedWord() {
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES", "-inlyAdminDoctor", "YES", "-inlyDoctorDemo", "YES"],
               screen: "Inly SI · Admin › Inly Doctor (mixed demo)")
        wait(5, "Doctor opens from -inlyAdminDoctor")
        see(app.staticTexts["Inly Doctor"].firstMatch, "screen title", timeout: 20)
        let headline = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "doctor.headline")).firstMatch
        see(headline, "headline", timeout: 15)
        see(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "needs a fix before the next build")).firstMatch,
            "mixed demo headline is a Fix", timeout: 10)
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "doctor.check.disk")).firstMatch,
            "disk check row", timeout: 10)
        see(app.staticTexts["WHAT TO DO"].firstMatch, "plain-language fix on a check that is not Clear", timeout: 10)
        see(app.staticTexts["Free space on this Mac"].firstMatch, "disk title", timeout: 5)
        see(app.staticTexts["Admin relay"].firstMatch, "relay title", timeout: 5)
        see(app.staticTexts["What left your phone"].firstMatch, "ledger title", timeout: 5)
        see(app.staticTexts["Nothing has left your phone."].firstMatch, "empty ledger copy", timeout: 5)
        _ = snap("doctor-mixed")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ").lowercased()
        XCTAssertFalse(copy.contains("steady"), "user copy must not say steady")
        XCTAssertTrue(app.buttons["doctor.run"].exists, "Run checks is in the toolbar")
    }

    func testAllPassDemoHeadline() {
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES", "-inlyAdminDoctor", "YES", "-inlyDoctorDemo", "YES", "-inlyDoctorDemoKind", "allpass"],
               screen: "Inly Doctor (all-clear demo)")
        wait(5, "Doctor opens")
        see(app.staticTexts["Everything I checked looks fine."].firstMatch, "all-clear headline", timeout: 20)
        _ = snap("doctor-allpass")
        let copy = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ").lowercased()
        XCTAssertFalse(copy.contains("steady"))
    }

    func testDashboardCardOpensDoctor() {
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES", "-inlyDoctorDemo", "YES"], screen: "Inly SI · Admin dashboard with the Doctor card")
        wait(5, "dashboard appears")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "doctor.entry")).firstMatch
        see(card, "Inly Doctor dashboard card", timeout: 20)
        tap(card, "Inly Doctor card")
        wait(3, "Doctor screen opens")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "doctor.screen")).firstMatch,
            "Doctor screen", timeout: 15)
        _ = snap("doctor-from-dashboard")
    }
}
