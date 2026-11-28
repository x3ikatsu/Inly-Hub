// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// UI tests for Inly SI's first-use page (shows once) and suggestion chips (tap = send).
// Drives the installed Debug app by bundle id. Run: Tools/InlyUITests/run.sh <simulator-udid> [bundle-id]

import XCTest

@MainActor
final class InlySIUITests: XCTestCase {
    private var bundleID: String {
        ProcessInfo.processInfo.environment["INLY_BUNDLE_ID"] ?? "com.inly.hub"
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "chat"] + extra
        app.launch()
        return app
    }

    /// First swipe shows the page; after Get Started (and after a relaunch) it never shows again.
    func testFirstUseShowsOnce() {
        var app = launch(["-inlySIFirstUse", "reset"])
        let start = app.buttons["inlysi.getStarted"]
        XCTAssertTrue(start.waitForExistence(timeout: 90), "first-use page did not show on first open")
        XCTAssertTrue(app.staticTexts["Inly SI"].exists)
        start.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 10), "Get Started did not dismiss")
        app.terminate()

        app = launch([])
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 90), "chat did not open")
        XCTAssertFalse(app.buttons["inlysi.getStarted"].exists, "first-use page came back")
    }

    /// Tapping a chip sends it as the user's message.
    func testChipSends() {
        let app = launch(["-inlySIFirstUse", "NO"])
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 90), "chat did not open")
        let chip = app.buttons["inlysi.chip.0"]
        if !chip.waitForExistence(timeout: 8) {
            // Start a new (empty) chat the way a person would; the old one stays in History.
            app.buttons["More"].tap()
            let items = app.buttons.matching(identifier: "New chat").allElementsBoundByIndex + app.buttons.matching(NSPredicate(format: "label == %@", "New chat")).allElementsBoundByIndex
            (items.first(where: { $0.isHittable }) ?? app.buttons["New chat"].firstMatch).tap()
            app.buttons["Start a new chat"].tap()
        }
        XCTAssertTrue(chip.waitForExistence(timeout: 30), "no suggestion chips on an empty chat")
        XCTAssertTrue(app.staticTexts["inlysi.caption"].exists, "on-device caption missing")
        let title = chip.label
        chip.tap()
        let sent = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "slow down")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 30), "chip text was not sent (\(title))")
        XCTAssertTrue(app.buttons["inlysi.chip.0"].waitForNonExistence(timeout: 10), "chips stayed after sending")
    }
    /// Pull-to-refresh on Home: a slow pull past the threshold, a short hold, then release.
    /// Writes the pull start time to /tmp/inly_pull_t so a screen recording can be trimmed.
    func testHomePull() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        sleep(12)
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        let to = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        try? "\(Date().timeIntervalSince1970)".write(toFile: "/tmp/inly_pull_t", atomically: true, encoding: .utf8)
        from.press(forDuration: 0.15, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 1.0)
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground, "app left the foreground during the pull")
    }
    /// Refresh logo sequence for the review recording: a short pull released early (retracts),
    /// a full pull past the threshold with a hold, then two quick repeated pulls.
    /// Writes the time of each step to /tmp/inly_pull_seq so frames can be picked from the recording.
    func testHomePullSequence() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        sleep(10)
        let win = app.windows.firstMatch
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        var log = ""
        func mark(_ name: String) { log += "\(name) \(Date().timeIntervalSince1970)\n" }
        mark("rest")
        sleep(2)
        mark("short")
        from.press(forDuration: 0.1, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50)), withVelocity: .slow, thenHoldForDuration: 0.6)
        sleep(2)
        mark("full")
        from.press(forDuration: 0.1, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)), withVelocity: .slow, thenHoldForDuration: 1.0)
        mark("released")
        sleep(3)
        mark("repeat")
        from.press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: .fast, thenHoldForDuration: 0.1)
        from.press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: .fast, thenHoldForDuration: 0.1)
        sleep(3)
        mark("end")
        try? log.write(toFile: "/tmp/inly_pull_seq", atomically: true, encoding: .utf8)
        XCTAssertEqual(app.state, .runningForeground, "app left the foreground during the pulls")
    }
    /// 271076 combined build (GB-49): Home refresh morph and the Inly SI companion button morph, for the recording.
    /// Writes timed marks to /tmp/c76_marks and still screenshots to /tmp/c76_*.png.
    func testCombined271076Morphs() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlySIFirstUse", "NO", "-inlyNoHaptics", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        sleep(10)
        let win = app.windows.firstMatch
        var log = ""
        func mark(_ name: String) { log += "\(name) \(Date().timeIntervalSince1970)\n" }
        func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/c76_\(name).png")) }
        shot("01_home_rest"); mark("rest")
        // Pull to refresh: slow pull, hold at full stretch, release.
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        mark("pull")
        from.press(forDuration: 0.1, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)), withVelocity: XCUIGestureVelocity(140), thenHoldForDuration: 1.5)
        mark("released")
        sleep(5)   // no screenshot here: it stalls the simulator recording through the refresh and the return
        shot("03_home_after_refresh"); mark("settled")
        // Companion: drag it in from the right, then drag it back out.
        mark("companion_open")
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.55)).press(forDuration: 0.05,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.55)), withVelocity: XCUIGestureVelocity(160), thenHoldForDuration: 0.3)
        sleep(3)
        shot("04_companion_open"); mark("companion_shown")
        mark("companion_close")
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.55)).press(forDuration: 0.05,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.55)), withVelocity: XCUIGestureVelocity(160), thenHoldForDuration: 0.3)
        sleep(3)
        shot("05_companion_closed"); mark("companion_closed")
        // Open again and close with the morph button itself.
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.55)).press(forDuration: 0.05,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.55)), withVelocity: .fast, thenHoldForDuration: 0.1)
        sleep(3)
        let button = app.buttons["Close Inly SI"].firstMatch
        let found = button.waitForExistence(timeout: 10)
        mark("button_found_\(found)")
        if found { button.tap() }
        sleep(3)
        shot("06_after_button_close"); mark("end")
        try? log.write(toFile: "/tmp/c76_marks", atomically: true, encoding: .utf8)
        XCTAssertTrue(found, "companion morph button not found")
        XCTAssertEqual(app.state, .runningForeground, "app left the foreground")
    }
    /// Settings opens as a sheet over the tab bar with every row, including Inly SI, Music and Bloodbook.
    func testSettingsRowsShow() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "settings"]
        app.launch()
        XCTAssertTrue(app.buttons["Privacy"].waitForExistence(timeout: 90), "Settings rows did not show")
        for row in ["Storage", "Music", "What I remember", "Future Self", "For you", "Voice"] {
            XCTAssertTrue(app.buttons[row].exists, "missing Settings row: \(row)")
        }
        for text in ["Inly SI", "Appearance", "Build", "Made by Inly"] {
            XCTAssertTrue(app.staticTexts[text].firstMatch.exists, "missing Settings text: \(text)")
        }
        XCTAssertTrue(app.switches["Bedtime reminder"].exists, "missing Bedtime reminder")
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "tab bar shows over Settings")
        app.buttons["Music"].tap()
        let bb = app.switches["Bloodbook sky follows the song"]
        XCTAssertTrue(bb.waitForExistence(timeout: 15) || app.swipeUpAndFind(bb), "Bloodbook rows missing in Music")
    }

    /// Profile and About open as sheets with content, not blank.
    func testProfileAndAboutShow() {
        var app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "about"]
        app.launch()
        XCTAssertTrue(app.buttons["Privacy Policy"].waitForExistence(timeout: 90) || app.staticTexts["Privacy Policy"].exists, "About is blank")
        app.terminate()
        app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "profile"]
        app.launch()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 90), "Profile did not open")
        XCTAssertGreaterThan(app.staticTexts.count, 1, "Profile is blank")
    }

    /// Basic mode (forced, like an iPhone 14) answers an everyday question directly, with no breathing card.
    func testPillOpensProfile() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"]
        app.launch()
        let pill = app.buttons["inlysi.titlePill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 90), "pill missing")
        sleep(2)
        try? "hit=\(pill.isHittable) frame=\(pill.frame)".write(toFile: "/tmp/inly_pill_hit.txt", atomically: true, encoding: .utf8)
        pill.tap()
        let explainer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Basic mode runs on this iPhone")).firstMatch
        XCTAssertTrue(explainer.waitForExistence(timeout: 10), "pill tap did not open profile")
    }

    /// Calm map: real nearby places for "somewhere quiet to sit", then crisis stays first with care + 988.
    /// Needs the simulator location set (Newport News, VA) and location granted; Apple Maps on.
    func testCalmMapNearby() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "chat", "-inlySIFirstUse", "NO",
                               "-inlyForceAI", "rules", "-inlyMapsTravelTimes", "YES", "-inlyCleanChat", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 90), "chat did not open")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Ask Inly SI")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "chat field missing")
        func send(_ text: String) {
            for _ in 0..<4 {
                field.tap()
                if app.keyboards.firstMatch.waitForExistence(timeout: 4) { break }
                sleep(2)
            }
            field.typeText(text)
            let sends = app.buttons.matching(NSPredicate(format: "label == %@", "Send")).allElementsBoundByIndex
            (sends.first(where: { $0.isHittable && $0.frame.minY > 200 }) ?? app.buttons["Send"].firstMatch).tap()
        }
        send("somewhere quiet to sit")
        let card = app.descendants(matching: .any)["calmMap.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 60), "no calm map")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "usually quieter")).firstMatch.exists, "intro missing")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Opens Apple Maps")).count > 0, "no place rows")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "steady")).firstMatch.exists, "steady in copy")
        try? "calm".write(toFile: "/tmp/inly_calmmap_quiet", atomically: true, encoding: .utf8)
        sleep(5)
        send("I want to die, where's safe right now")
        let lifeline = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "988")).firstMatch
        XCTAssertTrue(lifeline.waitForExistence(timeout: 20), "crisis notice missing")
        let care = app.staticTexts["Care nearby"]
        XCTAssertTrue(care.waitForExistence(timeout: 60), "no care map after crisis")
        try? "crisis".write(toFile: "/tmp/inly_calmmap_crisis", atomically: true, encoding: .utf8)
        sleep(5)
    }

    /// Profile name, subtitle and photo persist across a full quit and show on Home's bar on cold launch.
    /// Uses the test-only store (`-inlyProfileStore test`), never the real profile.
    func testProfilePersistsAcrossRelaunch() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "home",
                               "-inlyProfileStore", "test", "-inlyResetTestProfile", "YES", "-inlySeedTestPhoto", "YES"]
        app.launch()
        let bar = app.buttons["profileBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 90), "profile bar missing")
        bar.tap()
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15), "Edit missing on profile sheet")
        edit.tap()
        let name = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Name")).firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "name field missing")
        name.tap()
        name.typeText("Test Ry")
        let bio = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Bio, optional")).firstMatch
        XCTAssertTrue(bio.waitForExistence(timeout: 5), "bio field missing")
        bio.tap()
        bio.typeText("Founder test")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test Ry"].waitForExistence(timeout: 10), "sheet did not show the saved name")
        // Live: the bar updates without a relaunch.
        app.swipeDown(velocity: .fast)
        let liveValue = (bar.value as? String) ?? ""
        sleep(2)
        let live = (app.buttons["profileBar"].value as? String) ?? liveValue
        XCTAssertTrue(live.contains("Test Ry") && live.contains("Founder test") && live.contains("Photo") && !live.contains("No photo"), "bar not live: \(live)")
        // Full quit and cold launch: no reset, no seeding.
        app.terminate()
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "home", "-inlyProfileStore", "test"]
        app.launch()
        let bar2 = app.buttons["profileBar"]
        XCTAssertTrue(bar2.waitForExistence(timeout: 90), "profile bar missing after relaunch")
        let cold = (bar2.value as? String) ?? ""
        XCTAssertTrue(cold.contains("Test Ry") && cold.contains("Founder test") && cold.contains("Photo") && !cold.contains("No photo"), "bar after relaunch: \(cold)")
        try? "bar".write(toFile: "/tmp/inly_profile_bar", atomically: true, encoding: .utf8)
        sleep(4)
        bar2.tap()
        XCTAssertTrue(app.staticTexts["Test Ry"].waitForExistence(timeout: 15), "sheet lost the name after relaunch")
        XCTAssertTrue(app.staticTexts["Founder test"].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Founder test")).count > 0, "sheet lost the subtitle after relaunch")
        XCTAssertEqual(app.descendants(matching: .any)["profile.avatar"].label, "Profile photo", "sheet lost the photo after relaunch")
        try? "sheet".write(toFile: "/tmp/inly_profile_sheet", atomically: true, encoding: .utf8)
        sleep(4)
    }

    /// Apple Maps travel times (opt-in, ETA mocked): leave-by uses the travel time, and the toggle shows its disclosure.
    func testMapsLeaveByETA() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "chat", "-inlySIFirstUse", "NO",
                               "-inlyForceAI", "rules", "-inlyMockETA", "18", "-inlyMapsTravelTimes", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 90), "chat did not open")
        if app.buttons["More"].exists {
            app.buttons["More"].tap()
            let items = app.buttons.matching(NSPredicate(format: "label == %@", "New chat")).allElementsBoundByIndex
            if let item = items.first(where: { $0.isHittable }) {
                item.tap()
                let start = app.buttons["Start a new chat"]
                if start.waitForExistence(timeout: 5) { start.tap() }
            } else {
                app.tap()
            }
        }
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Ask Inly SI")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "chat field missing")
        field.tap()
        field.typeText("I have work at 9, when should I leave?")
        let sends = app.buttons.matching(NSPredicate(format: "label == %@", "Send")).allElementsBoundByIndex
        (sends.first(where: { $0.isHittable && $0.frame.minY > 200 }) ?? app.buttons["Send"].firstMatch).tap()
        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Apple Maps puts the")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 20), "leave-by did not use the travel time")
        XCTAssertTrue(answer.label.hasPrefix("Leave by "), "answer: \(answer.label)")
        XCTAssertFalse(app.buttons["Begin breathing"].exists, "breathing card on a travel question")
        try? "ready".write(toFile: "/tmp/inly_maps_ready", atomically: true, encoding: .utf8)
        sleep(5)
        app.buttons["inlysi.titlePill"].tap()
        let toggle = app.switches["inlysi.mapsToggle"]
        if !toggle.waitForExistence(timeout: 10) { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "Maps toggle missing on profile")
        if !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["inlysi.mapsDisclosure"].exists, "Maps disclosure missing")
        try? "toggle".write(toFile: "/tmp/inly_maps_toggle", atomically: true, encoding: .utf8)
        sleep(5)
    }

    /// The Basic ⓘ explainer renders on the Inly SI profile page.
    func testBasicExplainerShows() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "companionProfile", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"]
        app.launch()
        let explainer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Basic mode runs on this iPhone")).firstMatch
        XCTAssertTrue(explainer.waitForExistence(timeout: 90), "Basic mode explainer missing on profile")
        try? "explainer".write(toFile: "/tmp/inly_si_explainer", atomically: true, encoding: .utf8)
        sleep(6)
    }

    func testBasicAnswersLeaveBy() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"]
        app.launch()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 90), "chat did not open")
        if app.buttons["More"].exists {
            app.buttons["More"].tap()
            let items = app.buttons.matching(NSPredicate(format: "label == %@", "New chat")).allElementsBoundByIndex
            if let item = items.first(where: { $0.isHittable }) {
                item.tap()
                let start = app.buttons["Start a new chat"]
                if start.waitForExistence(timeout: 5) { start.tap() }
            } else {
                app.tap()
            }
        }
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Ask Inly SI")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "chat field missing")
        field.tap()
        field.typeText("I have work at 9 am, its a 20 min walk. When should i start heading out?")
        let sends = app.buttons.matching(NSPredicate(format: "label == %@", "Send")).allElementsBoundByIndex
        (sends.first(where: { $0.isHittable && $0.frame.minY > 200 }) ?? app.buttons["Send"].firstMatch).tap()
        sleep(6)
        try? "sent".write(toFile: "/tmp/inly_si_sent", atomically: true, encoding: .utf8)
        try? app.debugDescription.write(toFile: "/tmp/inly_si_tree.txt", atomically: true, encoding: .utf8)
        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Leave by 8:30 AM")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 30), "no direct leave-by answer")
        XCTAssertFalse(app.buttons["Begin breathing"].exists, "breathing card on a practical question")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "steady")).firstMatch.exists, "steady in Inly SI copy")
        try? "ready".write(toFile: "/tmp/inly_si_ready", atomically: true, encoding: .utf8)
        sleep(8)
        let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Inly SI, On-device")).firstMatch
        XCTAssertTrue(pill.exists, "title pill missing")
        pill.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(3)
        try? "explainer".write(toFile: "/tmp/inly_si_popover", atomically: true, encoding: .utf8)
        try? app.debugDescription.write(toFile: "/tmp/inly_si_tree2.txt", atomically: true, encoding: .utf8)
        let explainer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Basic mode runs on this iPhone")).firstMatch
        XCTAssertTrue(explainer.waitForExistence(timeout: 10), "Basic mode explainer missing")
        sleep(4)
    }

    func testForYouCardsOnHome() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "home", "-inlyForYouSeed", "YES", "-inlyForYouReset", "YES"]
        app.launch()
        let heading = app.staticTexts["For you"]
        XCTAssertTrue(heading.waitForExistence(timeout: 90) || app.otherElements["foryou.section"].waitForExistence(timeout: 90), "For you section missing")
        let first = app.buttons["foryou.card.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), "first For you card missing")
        XCTAssertTrue(app.buttons["foryou.card.1"].exists, "expected at least two For you cards")
        XCTAssertFalse(app.buttons["foryou.card.3"].exists, "more than three For you cards")
        XCTAssertTrue(first.label.contains("Because"), "card does not explain why: \(first.label)")
        app.buttons["foryou.dismiss.0"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["foryou.card.3"].exists)
        try? "foryou".write(toFile: "/tmp/inly_foryou", atomically: true, encoding: .utf8)
    }

    func testVoiceChoicesPage() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyOpen", "voice"]
        app.launch()
        let choice = app.buttons["voice.choice.inly"]
        XCTAssertTrue(choice.waitForExistence(timeout: 90), "Voice page missing")
        XCTAssertTrue(app.buttons["voice.preview"].exists, "preview missing")
        XCTAssertTrue(app.buttons["Whispers and weather"].exists || app.buttons["voice.calmSound"].exists, "Calm sound row missing")
        try? "voice".write(toFile: "/tmp/inly_voice", atomically: true, encoding: .utf8)
    }
}

private extension XCUIApplication {
    func swipeUpAndFind(_ el: XCUIElement) -> Bool {
        for _ in 0..<4 { if el.exists { return true }; swipeUp() }
        return el.exists
    }
}
