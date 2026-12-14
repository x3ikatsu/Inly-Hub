import XCTest

/// Screenshot capture for the native menus (Ry, 14 Dec 2026). Debug launch flags only.
final class HubV6MenuShotsUITests: XCTestCase {
    let base = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoNotifPrompt", "YES", "-inlyNoFocusAsk", "YES"]

    @MainActor func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = base + extra
        app.launch()
        sleep(8)
        return app
    }

    @MainActor func snap(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor func testSendMenuKeyboardUp() {
        let app = launch(["-inlyOpen", "home", "-inlyFeedV6", "typing"])
        let field = app.textFields.firstMatch
        if field.exists { field.tap() }
        sleep(2)
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.press(forDuration: 1.0)
        sleep(2)
        snap("05b-send-menu-kb")
    }

    @MainActor func testSendMenuKeyboardDown() {
        let app = launch(["-inlyOpen", "home", "-inlyFeedV6", "full"])
        let caption = app.buttons["Add a comment"].firstMatch
        if caption.exists { caption.tap(); sleep(2) }
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.press(forDuration: 1.0)
        sleep(2)
        snap("05c-send-menu")
    }

    @MainActor func testHoldHome() {
        let app = launch(["-inlyOpen", "home"])
        let icon = app.buttons["Inly"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 5), app.debugDescription)
        icon.press(forDuration: 1.0)
        sleep(2)
        snap("09-hold-home")
    }

    @MainActor func testHoldLuv() {
        let app = launch(["-inlyOpen", "luv"])
        let icon = app.buttons["LUV"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 5), app.debugDescription)
        icon.press(forDuration: 1.0)
        sleep(2)
        snap("10-hold-luv")
    }

    @MainActor func testNavTapsSwitchIslands() {
        let app = launch(["-inlyOpen", "home"])
        let luv = app.buttons["LUV"].firstMatch, home = app.buttons["Inly"].firstMatch, h3r = app.buttons["H3r"].firstMatch
        XCTAssertTrue(h3r.waitForExistence(timeout: 8), app.debugDescription)
        luv.tap(); sleep(3); snap("nav-1-luv-active")
        h3r.tap(); sleep(3); snap("nav-2-h3r-active")
        home.tap(); sleep(3); snap("nav-3-home-active")
        h3r.tap(); sleep(3); snap("nav-4-h3r-again")
        luv.tap(); sleep(3); snap("nav-5-luv-again")
    }

    @MainActor func testFix1Shots() {
        var app = launch(["-inlyOpen", "home"])
        snap("f1-01-home-nav-rest")
        let pill = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        pill.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(2); snap("f1-02-feed-after-pill-drag")
        app.terminate()
        app = launch(["-inlyOpen", "home"])
        let icon = app.buttons["Inly"].firstMatch
        if icon.waitForExistence(timeout: 5) { icon.press(forDuration: 1.5); sleep(2); snap("f1-03-home-hold-menu") }
        app.terminate()
        app = launch(["-inlyOpen", "home"])
        let h = app.buttons["H3r"].firstMatch
        if h.waitForExistence(timeout: 5) { h.press(forDuration: 1.2); sleep(2); snap("f1-04-h3r-hold-menu") }
        app.terminate()
        app = launch(["-inlyOpen", "home", "-inlyFeedV6", "typing"])
        let f = app.textFields.firstMatch
        if f.exists { f.tap() }
        sleep(2); snap("f1-05-comment-keyboard-up")
        app.terminate()
        app = launch(["-inlyOpen", "word"])
        sleep(2); snap("f1-06-word-of-the-day")
        app.terminate()
        app = launch(["-inlyOpen", "home", "-inlyFeedV6", "share"])
        sleep(4); snap("f1-07-share-sheet")
    }

    @MainActor func holdShot(_ args: [String], icon: String, name: String) {
        let app = launch(["-inlyOpen", args.first ?? "home"] + Array(args.dropFirst()))
        let b = app.buttons[icon].firstMatch
        if b.waitForExistence(timeout: 5) { b.press(forDuration: 1.5); sleep(2); snap(name) }
        app.terminate()
    }

    @MainActor func testHoldLayouts() {
        holdShot(["home", "-inly.holdMenus.layout", "stacked"], icon: "Inly", name: "f1-10-home-hold-stacked")
        holdShot(["home", "-inly.holdMenus.layout", "sideBySide"], icon: "Inly", name: "f1-11-home-hold-side-by-side")
        holdShot(["luv", "-inly.holdMenus.layout", "stacked"], icon: "LUV", name: "f1-12-luv-hold-stacked")
        let app = launch(["-inlyOpen", "settings"])
        sleep(2); snap("f1-13-settings")
    }

    @MainActor func testAdLogoTravel() {
        let app = launch(["-inlyOpen", "home"])
        snap("f1-20-ad-start")
        let w = app.windows.firstMatch
        let from = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80))
        let to = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10))
        // The runloop spins while the drag plays, so a timer on the main queue can capture the frame mid-move.
        nonisolated(unsafe) let me = self
        for (i, t) in [3.0, 5.0, 7.0].enumerated() {
            Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in MainActor.assumeIsolated { me.snap("f1-21-ad-mid-move-\(i + 1)") } }
        }
        from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(3)
        snap("f1-22-home-end")
    }

    @MainActor func testMindCloudPage() {
        let app = launch(["-inlyOpen", "home"])
        let w = app.windows.firstMatch
        let from = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80))
        let to = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10))
        from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(4); snap("f2-01-mind-cloud-rest")
        sleep(6); snap("f2-02-mind-cloud-drift")
        sleep(6); snap("f2-03-mind-cloud-drift-later")
    }
}
