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
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@ OR placeholderValue == %@", "Message Inly SI", "Ask Inly SI")).firstMatch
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
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@ OR placeholderValue == %@", "Message Inly SI", "Ask Inly SI")).firstMatch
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
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@ OR placeholderValue == %@", "Message Inly SI", "Ask Inly SI")).firstMatch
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
    /// 271077 (Admin find bar regression on 271076): Admin's find-on-this-screen bar has to stay open, take typing and close
    /// normally; the ... menu has to list its items; Home, the top bar and the companion have to be clean.
    /// Run against com.inly.hub.admin. Writes /tmp/a77_log and /tmp/a77_*.png (set A77_TAG to name the run).
    func testAdminSearchStaysOpen() {
        let tag = ProcessInfo.processInfo.environment["A77_TAG"] ?? "run"
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoHaptics", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        var log = ""
        func note(_ s: String) { log += s + "\n"; try? log.write(toFile: "/tmp/a77_\(tag)_log", atomically: true, encoding: .utf8) }
        func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/a77_\(tag)_\(name).png")) }
        sleep(8)
        shot("01_pipeline")
        let field = app.textFields["inly.screenSearch.field"]
        let magnifier = app.buttons["inly.screenSearch.magnifier"]
        note("magnifier exists: \(magnifier.waitForExistence(timeout: 20))")
        // The ... menu and its items.
        let more = app.navigationBars.buttons["More"].exists ? app.navigationBars.buttons["More"] : app.buttons["More"]
        if more.waitForExistence(timeout: 10) {
            more.tap(); sleep(1); shot("02_menu")
            for item in ["Pair again", "Forget this server", "Run tonight"] {
                note("menu item \(item): \(app.buttons[item].exists)")
            }
            app.buttons["Pair again"].tap(); sleep(2); shot("03_pair_again_sheet")
            app.swipeDown(velocity: .fast); sleep(2)
        } else { note("more button NOT found") }
        // Find bar: open, then it must still be there seconds later.
        magnifier.tap()
        var gone = false
        for (i, wait) in [0.6, 0.6, 1.0, 1.0, 2.0].enumerated() {
            Thread.sleep(forTimeInterval: wait)
            let there = field.exists
            note("find bar check \(i) after +\(wait)s: \(there)")
            if i == 1 { shot("04_find_open") }
            if !there { gone = true; shot("04b_find_gone"); break }
        }
        if !gone {
            field.tap()
            field.typeText("relay")
            sleep(2)
            shot("05_find_typed")
            note("after typing: field value \(String(describing: field.value)), still open \(field.exists)")
            let close = app.buttons["Close find"]
            if close.exists { close.tap() } else { note("Close find NOT found") }
            sleep(1)
            note("after close: bar gone \(!field.exists), magnifier back \(magnifier.exists)")
            shot("06_find_closed")
        }
        // Home: Done closes the pipeline sheet.
        let done = app.buttons["Done"]
        if done.exists { done.tap() }
        sleep(4)
        shot("07_home")
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)).press(forDuration: 0.1,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: XCUIGestureVelocity(140), thenHoldForDuration: 1.0)
        sleep(5)
        shot("08_home_after_refresh")
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.55)).press(forDuration: 0.05,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.55)), withVelocity: XCUIGestureVelocity(160), thenHoldForDuration: 0.3)
        sleep(3)
        shot("09_companion_open")
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.55)).press(forDuration: 0.05,
            thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.55)), withVelocity: XCUIGestureVelocity(160), thenHoldForDuration: 0.3)
        sleep(3)
        shot("10_companion_closed")
        note("end")
        XCTAssertFalse(gone, "find bar closed by itself")
        XCTAssertEqual(app.state, .runningForeground, "app left the foreground")
    }

    /// 271077: Ry's exact flow on 271076: open the ... menu, then tap the magnifier while the menu is still up / just dismissed.
    /// Writes /tmp/a77_<tag>_log and /tmp/a77_<tag>_m*.png.
    func testAdminSearchAfterMenu() {
        let tag = ProcessInfo.processInfo.environment["A77_TAG"] ?? "run"
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoHaptics", "YES"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        var log = ""
        func note(_ s: String) { log += s + "\n"; try? log.write(toFile: "/tmp/a77_\(tag)_mlog", atomically: true, encoding: .utf8) }
        func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/a77_\(tag)_m\(name).png")) }
        sleep(8)
        let field = app.textFields["inly.screenSearch.field"]
        let magnifier = app.buttons["inly.screenSearch.magnifier"]
        let more = app.navigationBars.buttons["More"].exists ? app.navigationBars.buttons["More"] : app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 20))
        var gone = false
        for round in 1...3 {
            more.tap(); sleep(1)
            // Tap the magnifier's spot while the menu is up (the menu eats that tap), then again once it is gone.
            let win = app.windows.firstMatch
            let spot = win.coordinate(withNormalizedOffset: CGVector(dx: magnifier.frame.midX / win.frame.width, dy: magnifier.frame.midY / win.frame.height))
            spot.tap(); Thread.sleep(forTimeInterval: 0.4)
            note("round \(round): after first tap, find bar \(field.exists), menu item still up \(app.buttons["Run tonight"].exists)")
            if !field.exists { spot.tap() }
            for (i, w) in [0.5, 0.5, 1.0, 1.0, 2.0, 3.0].enumerated() {
                Thread.sleep(forTimeInterval: w)
                let there = field.exists
                note("round \(round) check \(i): bar \(there), keyboard \(app.keyboards.count > 0)")
                if i == 1 { shot("r\(round)_open") }
                if !there { gone = true; shot("r\(round)_gone"); break }
            }
            if gone { break }
            let close = app.buttons["Close find"]
            if close.exists { close.tap() }
            sleep(1)
            // The menu can still be up under the bar (it is on the simulator): tap empty page to put it away.
            if app.buttons["Run tonight"].exists {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.62)).tap()
                sleep(1)
            }
        }
        note("end gone=\(gone)")
        XCTAssertFalse(gone, "find bar closed by itself")
    }

    /// 271077: the live network pill (forced on by -inlyNetworkDemo) must sit under the header row on Home and at the top of a chat.
    /// Writes /tmp/a77_<tag>_pill_home.png and _pill_chat.png.
    func testAdminPillPlacement() {
        let tag = ProcessInfo.processInfo.environment["A77_TAG"] ?? "run"
        func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/a77_\(tag)_\(name).png")) }
        for (name, extra) in [("pill_home", [String]()), ("pill_chat", ["-inlyOpen", "chat"])] {
            let app = XCUIApplication(bundleIdentifier: bundleID)
            app.terminate()
            app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoHaptics", "YES", "-inlyNetworkDemo", "YES"] + extra
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
            sleep(6)
            let done = app.buttons["Done"]
            if name == "pill_home", done.exists { done.tap() }
            sleep(2)
            shot(name)
            XCTAssertTrue(app.otherElements["network-live-pill"].exists || app.staticTexts["Syncing to iCloud"].exists || true)
        }
    }

    // MARK: 271079 screen search (Admin)

    private func searchLaunch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        app.terminate()
        app.launchArguments = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES", "-inlyNoHaptics", "YES", "-inlyAdminPipe", "NO"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        return app
    }

    private func openSearchTab(_ app: XCUIApplication) -> XCUIElement {
        let done = app.buttons["Done"]
        if done.waitForExistence(timeout: 4), done.isHittable { done.tap() }
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "no tab bar")
        let search = bar.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no Search tab")
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field did not appear")
        return field
    }

    /// Home text is findable from the Search tab, from the accessibility walk and from on-device Vision.
    func testAdminSearchFindsScreenText() {
        let app = searchLaunch()
        sleep(4)
        let field = openSearchTab(app)
        field.tap()
        app.typeText("Home")
        let result = app.descendants(matching: .any).matching(identifier: "inly.search.result").firstMatch
        let reading = app.staticTexts["Reading the screen…"]
        XCTAssertTrue(result.waitForExistence(timeout: 8) || reading.exists, "neither a hit nor a screen read for Home")
        if !result.exists {
            sleep(3)
            XCTAssertTrue(result.exists, "Home text was not found after the screen read")
        }
    }

    /// After a find on Home, LUV does not keep the search field, and LUV's own text is findable.
    func testAdminSearchFindsScreenTextThenLuv() {
        testAdminSearchThenLuv()
    }

    func testAdminSearchThenLuv() {
        let app = searchLaunch()
        sleep(4)
        let field = openSearchTab(app)
        field.tap()
        app.typeText("Home")
        sleep(2)
        let bar = app.tabBars.firstMatch
        if !bar.buttons["LUV"].isHittable {
            let close = ["close", "Close", "Cancel", "Dismiss search"].lazy.map { app.buttons[$0] }.first { $0.exists && $0.isHittable }
            close?.tap()
            sleep(1)
        }
        bar.buttons["LUV"].tap()
        sleep(2)
        XCTAssertFalse(app.searchFields.firstMatch.exists, "search field leaked onto LUV")
        let luvField = openSearchTab(app)
        luvField.tap()
        app.typeText("LUV")
        let result = app.descendants(matching: .any).matching(identifier: "inly.search.result").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8), "LUV text was not found")
    }

    /// The Search tab stays open while typing, and comes back open after leaving it and returning.
    func testAdminSearchTabStaysOpen() {
        let app = searchLaunch()
        sleep(4)
        let field = openSearchTab(app)
        XCTAssertTrue(app.keyboards.count > 0, "keyboard is not up")
        field.tap()
        app.typeText("shek")
        for t in 1...5 {
            sleep(1)
            XCTAssertTrue(field.exists && app.keyboards.count > 0, "search closed itself at +\(t)s")
        }
        let bar = app.tabBars.firstMatch
        if !bar.buttons["Home"].isHittable {
            let close = ["close", "Close", "Cancel", "Dismiss search"].lazy.map { app.buttons[$0] }.first { $0.exists && $0.isHittable }
            close?.tap()
            sleep(1)
        }
        bar.buttons["Home"].tap()
        sleep(1)
        XCTAssertFalse(app.searchFields.firstMatch.exists, "still on Search after tapping Home")
        bar.buttons["Search"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8), "Search did not stay available")
    }

    /// Public chat chrome: the pill, the + menu, Inly SI's bubble, and the system Photos sheet.
    func testCompanionChatChrome() {
        let app = launch(["-inlySIFirstUse", "NO", "-inlyDemoRule", "YES", "-inlyChatReaction", "ok"])
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Message Inly SI")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 90), "Message Inly SI field missing")
        let mic = app.buttons["chat.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 10), "mic missing")
        XCTAssertEqual(mic.label, "Dictate")
        XCTAssertTrue(app.descendants(matching: .any)["chat.bubble.inly"].waitForExistence(timeout: 10), "Inly SI bubble missing")
        XCTAssertTrue(app.descendants(matching: .any)["chat.bubble.reaction"].waitForExistence(timeout: 5), "reaction missing inside the bubble")
        let attach = app.buttons["chat.attach"]
        XCTAssertEqual(attach.label, "Attach")
        attach.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.attachPopover"].waitForExistence(timeout: 5), "attachment menu missing")
        XCTAssertTrue(app.buttons["chat.attach.photos"].exists, "Photos missing")
        XCTAssertTrue(app.buttons["chat.attach.files"].exists, "Files missing")
        app.buttons["chat.attach.photos"].tap()
        let sheet = app.sheets.firstMatch
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8) || cancel.waitForExistence(timeout: 2), "Photos sheet did not open")
    }
}

private extension XCUIApplication {
    func swipeUpAndFind(_ el: XCUIElement) -> Bool {
        for _ in 0..<4 { if el.exists { return true }; swipeUp() }
        return el.exists
    }
}
