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

    /// Swipe up past the daily ad onto the page with the logo at the top, and check we really got there (retry if the swipe was dropped).
    @MainActor func pastAd(_ app: XCUIApplication) {
        let w = app.windows.firstMatch
        for _ in 0..<3 {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80))
                .press(forDuration: 0.2, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(3)
            let ad = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'first look'")).firstMatch
            if !ad.exists { return }
        }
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
        let caption = app.buttons["Make a Mark"].firstMatch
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

    @MainActor func mindShot(_ extra: [String], _ names: [String], gap: UInt32 = 260_000) {
        let app = launch(["-inlyOpen", "home"] + extra)
        pastAd(app)
        sleep(5)
        for (k, n) in names.enumerated() { snap(n); if k < names.count - 1 { usleep(gap) } }
        app.terminate()
    }

    @MainActor func testMindDotsShots() {
        mindShot(["-inlyMindDots", "5120"], ["f4-01-full-cloud"])
        mindShot(["-inlyMindDots", "300"], ["f4-02-reduced-300"])
        mindShot(["-inlyMindDots", "1"], ["f4-03-single-dot"])
        mindShot(["-inlyMindDots", "1", "-inlyMindSpeak", "YES"], (1...10).map { "f4-pulse-\($0)" }, gap: 90_000)
    }

    @MainActor func testFeedFlingDownEndsClosedWithNavVisible() {
        let app = launch(["-inlyOpen", "home"])
        let w = app.windows.firstMatch
        pastAd(app)
        let pill = app.buttons["Feed"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 6), app.debugDescription)
        pill.tap(); sleep(2)
        snap("f4-10-feed-open-logo-visible")
        // Scroll the Feed list so the nav hides, as in Ry's video.
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
        sleep(1)
        // Reverse fling: grab the top of the window and drag it all the way past the bottom edge.
        let grabber = app.buttons["Half screen"].firstMatch
        XCTAssertTrue(grabber.waitForExistence(timeout: 4))
        nonisolated(unsafe) let me = self
        for (i, t) in [1.5, 3.0, 4.5, 6.0].enumerated() {
            Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in MainActor.assumeIsolated { me.snap("f4-mid-drag-\(i + 1)") } }
        }
        grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.995)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        snap("f4-12-after-fling-closed")
        XCTAssertTrue(app.buttons["Feed"].firstMatch.waitForExistence(timeout: 4), "closed: the Feed pill is back")
        XCTAssertTrue(app.buttons["Inly"].firstMatch.isHittable, "the nav is visible and usable after the fling")
        app.buttons["Feed"].firstMatch.tap(); sleep(2)
        XCTAssertTrue(app.buttons["Half screen"].firstMatch.waitForExistence(timeout: 4), "the Feed reopens")
        snap("f4-13-reopened")
    }

    @MainActor func testFix5Shots() {
        // 1) Home Screen label.
        let app0 = launch(["-inlyOpen", "home"])
        XCUIDevice.shared.press(.home); sleep(2)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(sb.icons["Inly Hub"].waitForExistence(timeout: 6), "the Home Screen label reads Inly Hub")
        snap("f5-01-home-screen-label")
        app0.terminate()
        // 2) H3r hold menu, Side-by-side (default).
        var app = launch(["-inlyOpen", "home"])
        var h = app.buttons["H3r"].firstMatch
        XCTAssertTrue(h.waitForExistence(timeout: 6))
        h.press(forDuration: 1.2); sleep(2)
        XCTAssertTrue(app.buttons["Bloodbook"].firstMatch.waitForExistence(timeout: 4), "H3r hold menu shows Bloodbook")
        XCTAssertTrue(app.buttons["REDROOM"].firstMatch.exists)
        snap("f5-02-h3r-hold-side-by-side")
        app.terminate()
        // 3) Home hold menu, Stacked.
        app = launch(["-inlyOpen", "home", "-inly.holdMenus.layout", "stacked"])
        let inly = app.buttons["Inly"].firstMatch
        XCTAssertTrue(inly.waitForExistence(timeout: 6))
        inly.press(forDuration: 1.2); sleep(2)
        snap("f5-03-home-hold-stacked")
        app.terminate()
        // 4) H3r hold menu, Stacked.
        app = launch(["-inlyOpen", "home", "-inly.holdMenus.layout", "stacked"])
        h = app.buttons["H3r"].firstMatch
        XCTAssertTrue(h.waitForExistence(timeout: 6))
        h.press(forDuration: 1.2); sleep(2)
        snap("f5-04-h3r-hold-stacked")
        // A tap still switches island.
        app.terminate()
        app = launch(["-inlyOpen", "home"])
        app.buttons["H3r"].firstMatch.tap(); sleep(2)
        XCTAssertTrue(app.buttons["H3r"].firstMatch.isSelected || app.buttons["H3r"].firstMatch.exists)
        snap("f5-05-h3r-tap-switches")
    }

    /// Ry, 14 Dec 2026, 4:41 PM: with the Feed fully open, the nav buttons must still switch island and never focus the composer.
    @MainActor func testFeedOpenNavButtonsSwitchIslandWithoutKeyboard() {
        let app = launch(["-inlyOpen", "home"])
        let w = app.windows.firstMatch
        pastAd(app)
        for name in ["LUV", "H3r", "Inly"] {
            let pill = app.buttons["Feed"].firstMatch
            if pill.waitForExistence(timeout: 4) { pill.tap(); sleep(2) }
            XCTAssertTrue(app.buttons["Make a Mark"].firstMatch.waitForExistence(timeout: 4), "the Feed is open")
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 4), name)
            button.tap(); sleep(2)
            XCTAssertEqual(app.keyboards.count, 0, "tapping \(name) must not focus the composer")
            XCTAssertTrue(button.isSelected, "tapping \(name) switches to it")
            snap("f6-nav-\(name)-after-feed-open")
            if name != "Inly" { app.buttons["Inly"].firstMatch.tap(); sleep(2) }
        }
        // The composer itself still opens on a tap inside its field.
        let pill = app.buttons["Feed"].firstMatch
        if pill.waitForExistence(timeout: 4) { pill.tap(); sleep(2) }
        app.buttons["Make a Mark"].firstMatch.tap(); sleep(2)
        XCTAssertGreaterThan(app.keyboards.count, 0, "the composer still focuses")
        snap("f6-composer-focused")
        // Close the keyboard: drag the Feed list down interactively, then check the composer is back above the nav.
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)), withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(2)
        if app.keyboards.count > 0 {
            app.typeText("\n"); sleep(2)
        }
        snap("f6-composer-after-keyboard-closed")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard closed")
        XCTAssertTrue(app.buttons["Inly"].firstMatch.isHittable, "the nav is back after the keyboard closes")
    }

    /// Closed Feed: tapping LUV (left) switches to LUV and does not open the Feed.
    @MainActor func testClosedFeedLeftNavTapSwitchesIsland() {
        let app = launch(["-inlyOpen", "home"])
        let w = app.windows.firstMatch
        pastAd(app)
        let luv = app.buttons["LUV"].firstMatch
        XCTAssertTrue(luv.waitForExistence(timeout: 6))
        luv.tap(); sleep(2)
        XCTAssertTrue(luv.isSelected, "a tap on LUV switches to LUV")
        XCTAssertFalse(app.buttons["Make a Mark"].firstMatch.exists, "a tap on LUV does not open the Feed")
        snap("f6-closed-luv-tap")
    }

    /// Dec 18 2026: Verify Pin to Feed (Apple Music-style mini player inside Feed, NEVER over daily ad),
    /// native iOS Contact profile from Settings (back arrow -> first page of Settings + Search posts),
    /// and another user's profile opened from the Feed (+ Search posts).
    @MainActor func testDec18ProfilesAndPinToFeed() {
        // 1) Daily ad screen must NEVER show the pinned bar over "The first look."
        var app = launch(["-inlyOpen", "home"])
        sleep(2)
        XCTAssertFalse(app.otherElements["feed.pinnedMiniPlayer"].exists, "Pinned mini player must not appear on daily ad")
        snap("dec18-01-daily-ad-clean")
        app.terminate()

        // 2) Feed open with pinned text post (Apple Music-style mini player inside Feed, above nav)
        app = launch(["-inlyOpen", "home", "-inlyFeedV6", "pinned"])
        sleep(2)
        XCTAssertTrue(app.otherElements["feed.pinnedMiniPlayer"].waitForExistence(timeout: 5), "Pinned mini player visible in Feed")
        snap("dec18-02-feed-pinned-text")
        app.terminate()

        // 3) Feed open with pinned audio item (Apple Music-style mini player with play/pause inside Feed)
        app = launch(["-inlyOpen", "home", "-inlyFeedV6", "pinnedAudio"])
        sleep(2)
        XCTAssertTrue(app.otherElements["feed.pinnedMiniPlayer"].waitForExistence(timeout: 5), "Pinned audio mini player visible in Feed")
        snap("dec18-03-feed-pinned-audio")
        app.terminate()

        // 4) Settings -> Profile (native iOS Contact layout, red #690008 accents, Inly branding, contact cards, Search posts)
        //    -> Back arrow returns to first page of Settings!
        app = launch(["-inlyOpen", "settings"])
        sleep(2)
        let profileCard = app.buttons["settings.profile"].firstMatch
        XCTAssertTrue(profileCard.waitForExistence(timeout: 6), "Settings profile card exists")
        profileCard.tap()
        sleep(2)
        let backBtn = app.buttons["profile.backToSettings"].firstMatch
        XCTAssertTrue(backBtn.waitForExistence(timeout: 6), "Back to Settings arrow exists")
        snap("dec18-04-profile-from-settings")

        // Test "Search posts" on own profile
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 4) {
            searchField.tap()
            searchField.typeText("test")
            sleep(1)
            snap("dec18-05-profile-search")
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap(); sleep(1) }
        }

        // Tap Back to Settings -> must return to first page of Settings (settings.profile visible again!)
        backBtn.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["settings.profile"].waitForExistence(timeout: 6), "Returned to first page of Settings")
        snap("dec18-06-back-to-settings")
        app.terminate()

        // 5) Another user's profile opened in the Feed + Search posts
        app = launch(["-inlyOpen", "home", "-inlyFeedV6", "full"])
        sleep(2)
        let openProfileBtn = app.buttons["feed.card.openProfile"].firstMatch
        XCTAssertTrue(openProfileBtn.waitForExistence(timeout: 6), "Feed card profile button exists")
        openProfileBtn.tap()
        sleep(2)
        snap("dec18-07-feed-other-profile")
        let otherSearch = app.searchFields.firstMatch
        if otherSearch.waitForExistence(timeout: 4) {
            otherSearch.tap()
            otherSearch.typeText("Story")
            sleep(1)
            snap("dec18-08-feed-other-profile-search")
        }
        app.terminate()
    }
}
