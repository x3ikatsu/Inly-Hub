// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// P2: every screen, tab and sheet in the public app (and the same shared screens in Inly Admin).

import XCTest

@MainActor
final class P2ScreensTests: RigorousCase {
    override var phase: String { "P2" }

    /// Route → what must be visible once it opens.
    private let routes: [(route: String, title: String, mark: String?)] = [
        ("home", "Home", nil),
        ("luv", "LUV tab", nil),
        ("her", "H3r tab", nil),
        ("bb", "Bloodbook", nil),
        ("rr", "RR", nil),
        ("chat", "Inly SI chat", "Back"),
        ("settings", "Settings", "Privacy"),
        ("about", "About", nil),
        ("profile", "Profile", nil),
        ("memories", "What I remember", nil),
        ("sessions", "Your sessions", nil),
        ("futureself", "Future Self", nil),
        ("menu", "Home menu", nil),
        ("voice", "Voice", nil),
    ]

    private func visit(_ bundle: String) {
        for r in routes {
            launch(bundle, ["-inlyOpen", r.route, "-inlySIFirstUse", "NO", "-inlyProfileStore", "test"], screen: r.title)
            wait(4, "let \(r.title) settle")
            if let m = r.mark { see(button(m), "\(r.title): \(m)", timeout: 60) }
            step("assert", "\(r.title) drew something", expect: "at least one element on screen") {
                let n = app.descendants(matching: .any).count
                return (n > 3 && app.state == .runningForeground, "\(n) elements, state \(app.state.rawValue)")
            }
            noSteady(r.title)
            oneGrabber(r.title)
            app.terminate()
        }
    }

    func testEveryScreenPublic() { visit(RunEnv.hub) }
    func testEveryScreenAdmin() throws { try requireAdmin(); visit(RunEnv.admin) }

    func testSettingsEveryRow() {
        launch(RunEnv.hub, ["-inlyOpen", "settings"], screen: "Settings")
        see(button("Privacy"), "Settings › Privacy row", timeout: 90)
        for row in ["Storage", "Music", "What I remember", "Future Self", "For you", "Voice"] { seeScrolling(button(row), "Settings row \(row)") }
        for text in ["Inly SI", "Appearance", "Build", "Made by Inly"] { seeScrolling(app.staticTexts[text].firstMatch, "Settings text \(text)") }
        _ = snap("settings-bottom")
        app.swipeDown(); app.swipeDown()
        step("assert", "tab bar under Settings", expect: "not tappable over Settings") {
            let hit = app.tabBars.firstMatch.isHittable
            return (!hit, hit ? "tab bar is tappable over the sheet" : "hidden behind the sheet")
        }
        for row in ["Storage", "Music", "Voice", "For you", "What I remember", "Future Self", "Privacy"] {
            seeScrolling(button(row), "Settings row \(row) before tapping")
            if tap(button(row), "Settings › \(row)") {
                wait(2, "\(row) opens")
                noSteady(row)
                oneGrabber(row)
                step("navigate", "back from \(row)", expect: "Settings list again") {
                    // Pushed rows go back; rows that open their own sheet close with X or a swipe down.
                    let back = app.navigationBars.buttons.firstMatch
                    let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Done", "Back"])).firstMatch
                    if back.exists && back.isHittable { back.tap() } else if close.exists && close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
                    var n = 0
                    while !button("Privacy").exists && n < 5 { app.swipeDown(); n += 1 }
                    return (button("Privacy").waitForExistence(timeout: 10), button("Privacy").exists ? "Settings list" : "still on \(row)")
                }
            }
        }
    }

    func testTabsSwitch() {
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(6, "Home settles")
        for t in app.tabBars.buttons.allElementsBoundByIndex.prefix(6) {
            let name = t.label
            tap(t, "tab \(name)")
            wait(2, "\(name) settles")
            noSteady(name)
        }
    }
}
