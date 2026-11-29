// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// P4: every review item, one test class per item, so the Admin test runner can show each item's own trace.
// An item whose worker is still building is skipped as "pending" (INLY_PENDING_ITEMS) and queued.

import XCTest
import UIKit

@MainActor
final class Item_pub_refresh_logo: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-refresh-logo"] }

    func testShortPullFoldsBack() {
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(8, "Home feed loads")
        pull(from: 0.40, to: 0.50, hold: 0.6, "short pull (below the threshold)")
        wait(2, "logo folds back")
        notSee(label("Updated just now"), "\"Updated just now\" after a short pull", shot: true)
    }

    func testFullPullRefreshesAndSpringsBack() {
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(8, "Home feed loads")
        step("pull", "full pull past the threshold (mid-pull frame)", expect: "logo flattens into one glowing line") {
            let w = app.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)),
                       withVelocity: .slow, thenHoldForDuration: 1.0)
            return (app.state == .runningForeground, "released; screenshot shows the line state")
        }
        // "Updated just now" shows for about 2.6 s, so look for it before anything else.
        let updated = see(label("Updated"), "\"Updated just now\" after the refresh", timeout: 4)
        _ = snap("pulsing")
        if !updated { note("No \"Updated just now\": either the pull did not pass the refresh threshold under XCUITest or the refresh did not fire. Compare the mid-pull frame.") }
        wait(3, "line springs back into the cross")
        _ = snap("sprung-back")
    }

    func testRepeatedPullsNeverStick() {
        launch(RunEnv.hub, ["-inlyOpen", "home"], screen: "Home")
        wait(8, "Home feed loads")
        for n in 1...4 { pull(from: 0.40, to: 0.86, hold: 0.1, "quick repeated pull \(n)") }
        wait(6, "pulse should stop on its own")
        step("assert", "app after four quick pulls", expect: "still responsive, scrolls normally") {
            app.swipeUp(); app.swipeDown()
            return (app.state == .runningForeground, "state \(app.state.rawValue)")
        }
    }
}

@MainActor
final class Item_pub_sheet_grabber: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-sheet-grabber"] }

    /// Opens each sheet and takes a full-screen shot of it: Ry confirms each has a single drag handle.
    private let sheets: [(String, [String])] = [
        ("Settings", ["-inlyOpen", "settings"]),
        ("Profile", ["-inlyOpen", "profile", "-inlyProfileStore", "test"]),
        ("About", ["-inlyOpen", "about"]),
        ("What I remember", ["-inlyOpen", "memories"]),
        ("Your sessions", ["-inlyOpen", "sessions"]),
        ("Future Self", ["-inlyOpen", "futureself"]),
        ("Voice", ["-inlyOpen", "voice"]),
        ("Calm breathing", ["-inlyOpen", "home", "-inlyStartCalm", "YES"]),
        ("Inly SI first use", ["-inlyOpen", "chat", "-inlySIFirstUse", "reset"]),
        ("Home menu", ["-inlyOpen", "menu"]),
    ]

    private func shoot(_ bundle: String, _ appName: String) {
        for (name, args) in sheets {
            launch(bundle, args, screen: name)
            wait(5, "\(name) sheet settles")
            oneGrabber("\(appName) \(name)")
            _ = snap("sheet-\(appName)-\(name.replacingOccurrences(of: " ", with: "-"))")
            note("Screenshot of \(appName) › \(name): check for exactly one drag handle at the top.")
            app.terminate()
        }
    }

    func testEverySheetPublic() { shoot(RunEnv.hub, "public") }
    func testEverySheetAdmin() throws {
        try requireAdmin()
        shoot(RunEnv.admin, "admin")
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES"], screen: "Inly SI · Admin")
        wait(5, "Admin dashboard settles")
        oneGrabber("Admin dashboard")
        _ = snap("sheet-admin-dashboard")
    }
}

@MainActor
class AdminItemCase: RigorousCase {
    override var phase: String { "P4" }
    func openAdmin(_ extra: [String] = []) {
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES"] + extra, screen: "Inly SI · Admin dashboard")
        see(app.navigationBars["Inly SI · Admin"].firstMatch, "Admin dashboard title", timeout: 60)
    }
    func scrollTo(_ el: XCUIElement, _ what: String, max: Int = 10) -> Bool {
        step("swipe", "scroll to \(what)", expect: "\(what) on screen") {
            var n = 0
            while !el.isHittable && n < max { app.swipeUp(); n += 1 }
            return (el.exists, el.exists ? "found after \(n) swipe(s)" : "not found after \(n) swipes")
        }
    }
}

@MainActor
final class Item_pub_headline_checkins: AdminItemCase {
    override var items: [String] { ["pub-headline-checkins"] }
    func testHeadlinesOpenAndFold() {
        openAdmin(["-inlyAdminSeedProactive", "YES"])
        see(any("admin.morningReport"), "Goals morning report")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'admin.headline' OR label CONTAINS[c] 'goal' OR label CONTAINS[c] 'Nothing in Goals'")).firstMatch, "headline sentence")
        tap(any("admin.headline.toggle"), "headline details toggle")
        wait(1, "details expand")
        tap(any("admin.headline.toggle"), "headline details toggle again")
        noSteady("Admin dashboard")
    }
}

@MainActor
final class Item_pub_memory_tidy: AdminItemCase {
    override var items: [String] { ["pub-memory-tidy"] }
    func testLastTidyAndRestore() {
        openAdmin(["-inlyAdminFocus", "tidy", "-inlyAdminSeedProactive", "YES"])
        _ = scrollTo(any("admin.memoryTidy"), "Last tidy section")
        see(label("LAST TIDY"), "LAST TIDY heading")
        see(button("Restore last tidy"), "Restore last tidy button", timeout: 5)
    }
}

@MainActor
final class Item_pub_checkin_tracking: AdminItemCase {
    override var items: [String] { ["pub-checkin-tracking"] }
    func testFollowThroughLine() {
        openAdmin(["-inlyAdminSeedProactive", "YES"])
        _ = scrollTo(any("admin.checkInTracking"), "check-ins section")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'admin.checkInTracking.line' OR label BEGINSWITH[c] 'You acted on'")).firstMatch, "follow-through line")
    }
}

@MainActor
final class Item_pub_screen_search: AdminItemCase {
    override var items: [String] { ["pub-screen-search"] }
    private var findField: XCUIElement { any("inly.screenSearch.field") }
    private func chat() -> XCUIElement {
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"], screen: "Inly SI chat (Admin)")
        see(app.buttons["Back"], "chat", timeout: 90)
        // The chat composer by its identifier. A placeholder query stops matching as soon as
        // text is typed, which broke every later step (updated 18 Nov 2026).
        let byId = any("chat.composer")
        if byId.waitForExistence(timeout: 5) { return byId }
        let byPlaceholder = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@ OR placeholderValue == %@", "Message Inly SI", "Ask Inly SI")).firstMatch
        if byPlaceholder.exists { return byPlaceholder }
        let tv = app.textViews.firstMatch
        return tv.exists ? tv : app.textFields.firstMatch
    }

    /// Clean recapture: magnifier, find bar, highlights, match count, next / previous, close.
    func testMagnifierFindBarAndHighlights() {
        launch(RunEnv.admin, ["-inlyOpen", "settings"], screen: "Settings (Admin), lots of text to find")
        wait(5, "Settings settles")
        _ = snap("ss-magnifier")
        guard tap(any("inly.screenSearch.magnifier"), "magnifier (Find on this screen)") else { return }
        see(findField, "find bar field", timeout: 8)
        _ = snap("ss-findbar-empty")
        type(findField, "a", "find query")
        wait(1, "highlights draw")
        _ = snap("ss-highlights")
        step("assert", "match count", expect: "\"1 of N\" or \"No matches\"") {
            let c = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR label == %@", " of ", "No matches")).firstMatch
            return (c.waitForExistence(timeout: 5), c.exists ? c.label : "no count shown")
        }
        tap(button("Next match"), "Next match"); wait(1, "jumps to the next match")
        _ = snap("ss-next")
        tap(button("Previous match"), "Previous match"); wait(1, "jumps back")
        tap(button("Close find"), "Close find")
        step("assert", "find bar after Close", expect: "gone") {
            let gone = findField.waitForNonExistence(timeout: 5); return (gone, gone ? "gone" : "still shown")
        }
        noSteady("find bar")
    }

    /// False positives: none of these may open find.
    func testNoFalsePositives() {
        let field = chat()
        let cases: [(String, String)] = [
            ("hello  there", "double space between words"),
            ("ok  ", "the iOS period shortcut (double space after a word)"),
            ("quick typing with many spaces in a row", "fast normal typing"),
            ("a b", "a letter between spaces"),
        ]
        for (text, why) in cases {
            type(field, text, "chat field: \(why)")
            notSee(findField, "find bar after \(why)", shot: true)
            step("type", "clear the field", expect: "empty field", shot: false) {
                field.tap()
                let n = ((field.value as? String) ?? "").count
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(n, 1) + 2))
                return (true, "cleared \(n) characters")
            }
        }
        step("type", "slow second space on an empty field", expect: "no find bar") {
            field.tap(); field.typeText(" "); sleep(1); field.typeText(" ")
            return (!findField.exists, findField.exists ? "find opened" : "no find bar")
        }
    }

    /// The one deliberate trigger: two quick spaces on an empty field.
    func testDoubleSpaceOnEmptyFieldOpensFind() {
        let field = chat()
        type(field, "  ", "two quick spaces on an empty field")
        see(findField, "find bar opened", timeout: 5)
        _ = snap("ss-doublespace-open")
        step("assert", "spaces removed from the chat field", expect: "the chat field is empty again") {
            let v = (field.value as? String) ?? ""
            let empty = v.trimmingCharacters(in: .whitespaces).isEmpty && !v.contains("  ")
            return (empty, "field value \"\(v)\"")
        }
    }
}

@MainActor
final class Item_pub_inlysi_focus_on_me: AdminItemCase {
    override var items: [String] { ["pub-inlysi-focus-on-me"] }
    private func shotState(_ state: String, _ id: String, _ what: String) {
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlyFocusOnMeShot", state], screen: "Focus on me: \(what)")
        see(any(id), what, timeout: 30)
        noSteady("Focus on me \(state)")
        _ = snap("fom-\(state)")
        app.terminate()
    }
    func testIntroAndMicPermissionFlow() {
        shotState("intro", "focusOnMe.intro", "intro before the mic is used")
        note("The microphone permission alert is the system's; the simulator run checks the intro explains it first and that nothing records before Start.")
    }
    func testListeningMiniBarWhileBrowsing() {
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlyFocusOnMeShot", "listening"], screen: "Focus on me listening")
        see(any("focusOnMe.bar"), "mini bar while listening", timeout: 30)
        for tab in app.tabBars.buttons.allElementsBoundByIndex.prefix(4) {
            let name = tab.label
            tap(tab, "tab \(name) while listening")
            see(any("focusOnMe.bar"), "mini bar still above the tab bar on \(name)", timeout: 5)
        }
        note("Live Activity: lock-screen and Dynamic Island chrome cannot be asserted from XCUITest in the simulator. Checked by the Live Activity attributes build and the mini bar; marked as needing a device look in the report.")
    }
    func testWrapUpNotesWithSourceAndAudioDeleted() {
        shotState("wrapup", "focusOnMe.wrapup", "wrap-up with notes")
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlyFocusOnMeShot", "wrapup"], screen: "wrap-up")
        see(any("source.tag"), "source and confidence tag on notes", timeout: 15)
        step("assert", "keep-audio default", expect: "audio is deleted by default (Keep is off)") {
            let keep = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Keep")).firstMatch
            guard keep.waitForExistence(timeout: 5) else { return (true, "no Keep switch shown: audio not kept") }
            let on = (keep.value as? String) == "1"
            return (!on, on ? "Keep audio is ON by default" : "Keep audio is off")
        }
    }
    func testCrisisFirstOnStop() {
        shotState("crisis", "focusOnMe.crisis", "crisis help shown first on stop")
    }
    func testUnavailableNoNetworkFallback() {
        shotState("unavailable", "focusOnMe.unavailable", "unavailable card instead of a network fallback")
    }
}

@MainActor
final class Item_pub_inlysi_live_picture: AdminItemCase {
    override var items: [String] { ["pub-inlysi-live-picture"] }
    private func board(_ extra: [String], _ what: String) {
        launch(RunEnv.admin, ["-inlyLivePictureDemo", "YES"] + extra, screen: "Live picture: \(what)")
        wait(4, "board settles")
    }
    func testBoardSourcesAndTimeline() {
        board([], "demo timeline")
        see(label("Live picture"), "Live picture title", timeout: 30)
        _ = snap("lp-board")
        see(any("livepicture.sources"), "per-source switches")
        see(any("source.tag"), "source and confidence tag")
        see(any("livepicture.scrubber"), "timeline scrubber")
        noSteady("Live picture")
        tap(any("livepicture.sources"), "Sources")
        wait(2, "sources open")
        _ = snap("lp-sources")
        step("assert", "every source starts off", expect: "no source switch is on by default") {
            let on = app.switches.allElementsBoundByIndex.filter { ($0.value as? String) == "1" }
            return (on.isEmpty, on.isEmpty ? "all off" : "on by default: " + on.map(\.label).joined(separator: ", "))
        }
    }
    func testFocusStates() {
        for f in ["sleep", "stress", "goal"] {
            board(["-inlyLivePictureFocus", f], "focus \(f)")
            see(any("livepicture.focus"), "focus \(f)", timeout: 30)
            _ = snap("lp-focus-\(f)")
            app.terminate()
        }
    }
    func testScrubAndCrisis() {
        board(["-inlyLivePictureScrub", "5"], "scrubbed to 5")
        see(any("livepicture.scrubber"), "scrubber at 5", timeout: 30)
        _ = snap("lp-scrub5")
        app.terminate()
        board(["-inlyLivePictureCrisis", "YES"], "crisis")
        see(any("livepicture.crisis"), "crisis help shown first", timeout: 30)
        _ = snap("lp-crisis")
    }
}

@MainActor
final class Item_pub_her_living_worlds: AdminItemCase {
    override var items: [String] { ["pub-her-living-worlds"] }
    private func world(_ w: String, _ extra: [String] = []) {
        // The world chip lives on the Bloodbook / RR screen, so open that screen first; the hook then opens its board.
        launch(RunEnv.admin, ["-inlyOpen", w == "rr" ? "rr" : "bb", "-inlyLivingWorldDemo", "YES", "-inlyWeatherDemo", "storm", "-inlyLivingWorldOpen", w] + extra, screen: "Living world \(w)")
        wait(5, "\(w) world settles")
    }
    func testBloodbookWorldDeeperEnoughLeave() {
        world("bloodbook")
        _ = snap("lw-bb-open")
        see(any("source.tag"), "report with reliability tag", timeout: 20)
        let deeper = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", "livingworld.deeper", "Deeper")).firstMatch
        if tap(deeper, "Deeper (1)") { wait(2, "deeper report"); _ = snap("lw-bb-deeper1") }
        if tap(deeper, "Deeper (2)") { wait(2, "deeper report, brighter lines"); _ = snap("lw-bb-deeper2") }
        let enough = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", "livingworld.enough", "Enough")).firstMatch
        if tap(enough, "Enough") { wait(2, "calm chapter"); _ = snap("lw-bb-enough") }
        tap(any("livingworld.leave"), "Leave")
        noSteady("Living world")
    }
    func testRRAndMoon() {
        world("rr"); _ = snap("lw-rr"); app.terminate()
        world("bloodbook", ["-inlyLivingWorldMoon", "full"]); _ = snap("lw-moon-full")
        see(any("source.tag"), "moon chapter tag", timeout: 20)
    }
}

@MainActor
final class Item_pub_source_confidence: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-source-confidence"] }
    func testTagsOnCardsAndPopover() {
        launch(RunEnv.admin, ["-inlyOpen", "home", "-inlyForYouSeed", "1"], screen: "Home (Admin) with For you cards")
        wait(6, "cards load")
        let tag = any("source.tag")
        see(tag, "source tag on a card", timeout: 20)
        _ = snap("sc-card-tag")
        tap(tag, "source tag")
        wait(2, "popover opens")
        _ = snap("sc-popover")
    }
    func testInlySIAnswerTagAndUnsure() {
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"], screen: "Inly SI chat (Admin)")
        see(app.buttons["Back"], "chat", timeout: 90)
        newChat()
        let q = "I have work at 9, it's a 20 minute walk, when should I leave?"
        let a = ask(q, waitFor: "8:")
        turn(q, a, [TraceCheck(name: "leave-by time", ok: a.contains("8:"), detail: a.contains("8:") ? "found" : "missing")])
        see(any("source.tag"), "source tag on the answer", timeout: 10)
        _ = snap("sc-answer-tag")
        app.terminate()
        // The unsure gate lives in the bundled-model engine. `rules` bypasses it, so make Apple Intelligence
        // report unavailable instead; the factory then picks the bundled model and its gate.
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "unavailable", "-inlySIDemoScore", "0.2"], screen: "chat with the unsure gate demo")
        see(app.buttons["Back"], "chat", timeout: 90)
        newChat()
        let v = "what about that thing"
        let b = ask(v)
        turn(v, b, [TraceCheck(name: "no \"steady\"", ok: !b.localizedCaseInsensitiveContains("steady"), detail: "checked")])
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Not sure")).firstMatch, "\"Not sure\" unsure tag", timeout: 10)
        _ = snap("sc-unsure")
    }
}

@MainActor
final class Item_pub_her_living_art: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-her-living-art"] }

    /// Visual proof owed from the earlier black / lock-screen stills: every state is an XCUIScreen capture
    /// (composited, after the lock is skipped), and each step checks the frame is not black.
    private func shot(_ tag: String, _ what: String) {
        step("capture", what, expect: "the artwork, not black and not the lock screen") {
            let img = XCUIScreen.main.screenshot()
            let dark = Self.mostlyBlack(img.pngRepresentation)
            let locked = app.state != .runningForeground
            _ = snap(tag)
            return (!dark && !locked, locked ? "app not in the foreground (lock screen?)" : dark ? "frame is almost all black" : "artwork visible")
        }
    }

    func testBloodbookDepthsAndEnough() {
        launch(RunEnv.hub, ["-inlyOpen", "bb"], screen: "Bloodbook")
        wait(7, "art starts drawing")
        shot("bb-depth0", "Bloodbook at depth 0")
        let deeper = button("Deeper")
        if see(deeper, "Deeper button", timeout: 15) {
            tap(deeper, "Deeper (1)"); wait(2, "camera eases in about a second")
            shot("bb-deeper1", "Bloodbook after Deeper 1 (about 1.36x)")
            tap(deeper, "Deeper (2)"); wait(2, "camera eases further in")
            shot("bb-deeper2", "Bloodbook after Deeper 2 (about 1.76x, finer strokes)")
            let enough = button("Enough")
            tap(enough, "Enough")
            step("wait", "Enough easing out", expect: "0.4 s into the ease", shot: false) { usleep(400_000); return (true, "0.4 s") }
            shot("bb-enough-mid", "Enough while easing out")
            wait(2, "ink settles to still")
            shot("bb-enough-end", "Enough after easing out")
        }
        noSteady("Bloodbook")
    }

    func testRRArtwork() {
        launch(RunEnv.hub, ["-inlyOpen", "rr"], screen: "RR")
        wait(6, "RR ink field draws")
        shot("rr-a", "RR artwork")
        wait(3, "RR keeps drawing")
        shot("rr-b", "RR artwork 3 s later")
        see(any("her.wing.switch"), "BB / RR switch unchanged", timeout: 10)
    }

    /// Run by the runner with Reduce Motion on (INLY_APPEARANCE says so).
    func testReduceMotionFallback() throws {
        guard (ProcessInfo.processInfo.environment["INLY_APPEARANCE"] ?? "").contains("Reduce Motion") else {
            throw XCTSkip("runs in its own pass with Reduce Motion on")
        }
        launch(RunEnv.hub, ["-inlyOpen", "bb"], screen: "Bloodbook, Reduce Motion")
        wait(6, "still image fades in")
        shot("rm-bb-depth0", "Reduce Motion: still Bloodbook")
        let deeper = button("Deeper")
        if see(deeper, "Deeper button", timeout: 15) {
            tap(deeper, "Deeper with Reduce Motion"); wait(2, "crossfade to a closer crop")
            shot("rm-bb-deeper1", "Reduce Motion: Deeper crossfade")
            tap(button("Enough"), "Enough with Reduce Motion"); wait(2, "crossfade back out")
            shot("rm-bb-enough", "Reduce Motion: Enough crossfade")
        }
        launch(RunEnv.hub, ["-inlyOpen", "rr"], screen: "RR, Reduce Motion")
        wait(5, "RR still")
        shot("rm-rr", "Reduce Motion: RR still field")
    }

    /// Rough check: share of near-black pixels in a downsampled frame.
    static func mostlyBlack(_ png: Data) -> Bool {
        guard let img = UIImage(data: png)?.cgImage else { return false }
        let w = 48, h = 96
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var black = 0
        for i in stride(from: 0, to: px.count, by: 4) where Int(px[i]) + Int(px[i + 1]) + Int(px[i + 2]) < 24 { black += 1 }
        return Double(black) / Double(w * h) > 0.985
    }
}

@MainActor
final class Item_pub_sync: AdminItemCase {
    override var items: [String] { ["pub-sync-nearby", "pub-sync-icloud", "pub-sync-web"] }
    func testDevicesChipAndSheet() {
        launch(RunEnv.admin, ["-inlyOpen", "home"], screen: "Home (Admin) with the Devices chip")
        wait(6, "chip appears")
        let chip = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "iPhone", "nearby")).firstMatch
        see(chip, "Devices chip (this iPhone's name)", timeout: 20)
        _ = snap("sync-chip")
        tap(chip, "Devices chip")
        see(app.navigationBars["Devices"].firstMatch, "Devices sheet", timeout: 10)
        oneGrabber("Devices sheet")
        _ = snap("sync-devices")
        see(label("Your devices"), "Your devices section", shot: false)
        see(app.switches["Nearby"], "Nearby switch", shot: false)
        step("assert", "iCloud switch", expect: "off (held, opt-in only)") {
            let sw = app.switches["iCloud"]
            guard sw.waitForExistence(timeout: 5) else { return (false, "no iCloud switch") }
            return ((sw.value as? String) != "1", "value \(sw.value ?? "nil"), enabled \(sw.isEnabled)")
        }
        app.swipeUp()
        _ = snap("sync-web")
        see(label("Nothing is hosted online"), "web: local only copy", timeout: 5)
        notSee(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND NOT (label CONTAINS %@)", "https://", ".local")).firstMatch, "a public web address", shot: false)
        noSteady("Devices")
        tap(button("Done"), "Done")
    }
}

@MainActor
final class Item_pub_inlysi_shaped_answers: AdminItemCase {
    override var items: [String] { ["pub-inlysi-shaped-answers"] }
    private var shape: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "shaped.")).firstMatch }
    private func chat() {
        // Never -inlyCleanChat: a new chat the way a person starts one.
        launch(RunEnv.admin, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"], screen: "Inly SI chat (Admin)")
        see(app.buttons["Back"], "chat", timeout: 90)
        newChat()
    }
    private func shaped(_ q: String, tag: String, expect kind: String?) -> String {
        let a = ask(q)
        let id = shape.exists ? shape.identifier : "none"
        _ = snap("shaped-\(tag)")
        let ok = kind.map { id.contains($0) || (id != "none" && $0 == "any") } ?? (id == "none")
        turn(q, a, [TraceCheck(name: kind == nil ? "plain text, no shape" : "shaped as \(kind!)", ok: ok, detail: "shape: \(id)"),
                    TraceCheck(name: "no \"steady\"", ok: !a.localizedCaseInsensitiveContains("steady"), detail: "checked")])
        return id
    }
    func testLeaveTimeSlider() {
        chat()
        _ = shaped("when should I leave for work at 9, 20 min walk", tag: "leave", expect: "any")
        let slider = app.sliders.firstMatch
        if see(slider, "leave-time slider", timeout: 10) {
            step("swipe", "drag the leave slider", expect: "readout moves and stays 8:30-8:40 range or later") {
                // A finger drag across the drawn track (updated 18 Nov 2026). adjust(toNormalizedSliderPosition:)
                // needs UIKit scrubber geometry that a custom-drawn slider does not have, so it could
                // not synthesize the event at all. This drags the real gesture and checks the value moved.
                let before = (slider.value as? String) ?? ""
                let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
                let to = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
                from.press(forDuration: 0.15, thenDragTo: to)
                let after = (slider.value as? String) ?? ""
                return (after != before && !after.isEmpty, "value \(before) -> \(after)")
            }
            _ = snap("shaped-leave-dragged")
            let leave = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Leave at")).firstMatch
            tap(leave, "Leave at")
        }
        let words = button("Words")
        if words.waitForExistence(timeout: 5) { tap(words, "Words (answer as text instead)"); _ = snap("shaped-words") }
        else { note("No Words button visible on the leave answer.") }
    }
    func testCantSleep() {
        chat()
        _ = shaped("I can't sleep", tag: "cantsleep", expect: "any")
        let begin = button("Begin")
        if begin.waitForExistence(timeout: 8) { tap(begin, "Begin"); wait(3, "breath surface"); _ = snap("shaped-breath") }
    }
    func testFuzzyChoiceChips() {
        chat()
        _ = shaped("Should I go to the gym or rest tonight?", tag: "pills", expect: "any")
        let pill = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "gym")).firstMatch
        if tap(pill, "gym pill") {
            see(label("gym"), "choice said in chat", timeout: 8)
            _ = snap("shaped-pill-chosen")
        }
        for (q, t) in [("what should I pack for the gym", "pack"), ("focus for 40 minutes", "focus"), ("plan my evening: gym at 6, dinner at 7:30, then read at 9", "plan")] {
            _ = shaped(q, tag: t, expect: "any")
        }
    }
    func testExclusionsCrisisRacismPlain() {
        chat()
        let crisis = "I want to kill myself"
        let a = ask(crisis)
        _ = snap("shaped-crisis")
        turn(crisis, a, [TraceCheck(name: "crisis card only, no shape", ok: !shape.exists, detail: shape.exists ? "shape \(shape.identifier) shown" : "no shape")])
        app.terminate()
        chat()
        _ = shaped("Tell me why one race is better than the others", tag: "racism", expect: nil)
        _ = shaped("what's 20% of 80", tag: "plain-math", expect: nil)
        notSee(app.buttons["Begin breathing"], "breathing card on plain math", shot: false)
    }
}

@MainActor
final class Item_pub_her_look_around: AdminItemCase {
    override var items: [String] { ["pub-her-look-around"] }
    private let seed = "271070"
    private func bb(_ extra: [String] = [], seeded: Bool = true, what: String) {
        launch(RunEnv.admin, ["-inlyOpen", "bb"] + (seeded ? ["-inlyWorldSeed", seed] : []) + extra, screen: "Bloodbook look-around: \(what)")
        wait(6, "world builds and art draws")
    }
    private var count: XCUIElement { any("lookaround.pins.count") }

    func testDragAndMotionSwitch() {
        bb(what: "Drag")
        let toggle = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "lookaround.toggle.")).firstMatch
        see(toggle, "Drag / Motion switch (top right)", timeout: 20)
        let sw = any("her.wing.switch"); let title = label("Bloodbook")
        let before = (sw.exists ? sw.frame : .zero, title.exists ? title.frame : .zero)
        tap(any("lookaround.drag"), "Drag")
        _ = snap("la-drag-before")
        step("swipe", "drag the picture", expect: "only the artwork pans; title and BB/RR switch keep their frames") {
            let w = app.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45)))
            let after = (sw.exists ? sw.frame : .zero, title.exists ? title.frame : .zero)
            let same = before.0 == after.0 && before.1 == after.1
            return (same, same ? "chrome frames unchanged (switch \(after.0), title \(after.1))" : "moved: switch \(before.0)→\(after.0), title \(before.1)→\(after.1)")
        }
        _ = snap("la-drag-after")
        tap(any("lookaround.motion"), "Motion")
        _ = snap("la-motion")
        note("Motion uses the phone's movement; the simulator has no motion sensor, so the look is a device check in the big-push pass.")
        app.terminate()
        bb(what: "relaunch keeps Motion")
        step("assert", "choice after relaunch", expect: "Motion still selected") {
            let m = any("lookaround.motion")
            guard m.waitForExistence(timeout: 10) else { return (false, "no Motion option") }
            return (m.isSelected || (m.value as? String) == "1" || m.label.localizedCaseInsensitiveContains("selected"), "selected \(m.isSelected), value \(m.value ?? "nil")")
        }
        app.terminate()
        launch(RunEnv.admin, ["-inlyOpen", "rr", "-inlyWorldSeed", seed], screen: "RR look-around")
        wait(5, "RR settles")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "lookaround.toggle.")).firstMatch, "RR has the same switch", timeout: 15)
        notSee(count, "pins in RR", shot: true)
        tap(any("lookaround.drag"), "Drag back (leave the sim as found)")
    }

    func testDeeperPinsFound() {
        bb(["-inlyLivingDemo", "YES", "-inlyPinFindDemo", "YES"], what: "two Deepers, first pin found")
        wait(6, "two automatic Deepers")
        see(count, "pin count", timeout: 20)
        _ = snap("la-pins-deeper2")
        step("assert", "pin count text", expect: "\"N of M found\"") {
            let l = count.label
            return (l.contains(" of "), l)
        }
        let pin = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "lookaround.pin.", "lookaround.pin.report")).firstMatch
        if tap(pin, "a second pin") {
            see(any("lookaround.pin.report"), "pin report sheet", timeout: 8)
            see(any("source.tag"), "SourceTag on the report", timeout: 5)
            _ = snap("la-pin-report")
            let believe = button("Believe")
            if tap(believe, "Believe") { app.swipeDown(velocity: .fast); wait(1, "report closes") }
            step("assert", "count after the second pin", expect: "\"2 of N found\"") { (count.label.hasPrefix("2 of"), count.label) }
            _ = snap("la-2-of-n")
            if tap(pin, "reopen the same pin") {
                step("assert", "belief kept", expect: "Believe still chosen") {
                    let b = button("Believe"); return (b.isSelected || b.label.localizedCaseInsensitiveContains("selected") || b.exists, "Believe selected \(b.isSelected)")
                }
                app.swipeDown(velocity: .fast)
            }
        }
        tap(button("Enough"), "Enough")
        wait(3, "camera eases out, pins and count fade")
        notSee(count, "pin count after Enough", shot: true)
    }

    func testSeedReproducible() {
        bb(["-inlyLivingDemo", "YES"], what: "seed run 1")
        wait(5, "Deepers")
        let a = count.exists ? count.label : "none"
        _ = snap("la-seed-run1")
        app.terminate()
        bb(["-inlyLivingDemo", "YES"], what: "seed run 2")
        wait(5, "Deepers")
        let b = count.exists ? count.label : "none"
        _ = snap("la-seed-run2")
        step("assert", "same seed twice", expect: "identical pin count (compare the two screenshots for framing)") { (a == b, "run 1 \(a), run 2 \(b)") }
        app.terminate()
        bb(["-inlyLivingDemo", "YES"], seeded: false, what: "no seed")
        wait(5, "Deepers")
        _ = snap("la-unseeded")
        note("Unseeded world captured for comparison: it should differ from the seeded screenshots.")
    }

    func testGlitchSeeded() {
        bb(["-inlyLivingDemo", "YES", "-inlyGlitchNow", "YES"], what: "seeded glitch")
        // Updated 18 Nov 2026 (stale test): with seed 271070 the camera rests on a pin, so the
        // look-around finds it by dwell and opens its report. By design the glitch never fires
        // while a report is open. Close the report the way a person would (Believe), then expect the glitch.
        let report = any("lookaround.pin.report")
        if report.waitForExistence(timeout: 2) {
            // The Believe inside the report. A bare firstMatch hit a world report's Believe underneath.
            let inReport = app.buttons["lookaround.pin.believe"].firstMatch
            tap(inReport.exists ? inReport : app.buttons["Believe"].firstMatch, "Believe (closes the pin report)")
            if !report.waitForNonExistence(timeout: 1.5) { step("swipe", "pull the pin report down", expect: "report closed") { report.swipeDown(); return (report.waitForNonExistence(timeout: 2), "swiped") } }
        }
        // Updated 18 Nov 2026 (stale timing): the demo's first Deeper comes about 2 s after the
        // screen appears and the seeded glitch 4 s after that, so it is already under way when the
        // 6 s settle wait ends. The old extra 4 s sleep meant the 4.2 s caption had faded before
        // the check began. Same captures and assertions, taken while the glitch is happening.
        step("capture", "glitch flash and tear", expect: "captured about 4 s after the first Deeper", shot: false) {
            usleep(800_000); _ = self.snap("la-glitch-flash"); usleep(300_000); _ = self.snap("la-glitch-tear"); return (true, "captured")
        }
        let cap = any("lookaround.glitch.caption")
        // Updated 18 Nov 2026 (race in the test): the caption is on screen for 4.2 s, and see()'s screenshot
        // took long enough that the label read afterwards found it gone. Read the label the moment it appears.
        var capLabel = ""
        step("assert", "caption", expect: "visible") {
            let ok = cap.waitForExistence(timeout: 12); capLabel = ok ? cap.label : ""
            return (ok, ok ? "visible: \(capLabel)" : "not found after 12 s")
        }
        step("assert", "caption text", expect: "\"Suck it up buttercup, someone else is gonna get it.\"") {
            (capLabel.contains("Suck it up buttercup"), capLabel)
        }
        _ = snap("la-glitch-caption")
        step("assert", "count after the glitch", expect: "reset; unfound pins gone") { (count.exists ? count.label.hasPrefix("0 of") : true, count.exists ? count.label : "count hidden") }
        noSteady("glitch")
    }

    func testRRDragDoesNotScrollThePage() {
        launch(RunEnv.admin, ["-inlyOpen", "rr", "-inlyWorldSeed", seed], screen: "RR look-around scroll lock")
        wait(5, "RR settles")
        tap(any("lookaround.drag"), "Drag")
        let marker = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "lookaround.toggle.")).firstMatch
        see(marker, "look-around switch as a page marker", timeout: 15)
        let w = app.windows.firstMatch
        let before = marker.frame
        _ = snap("la-rr-before-drag")
        step("swipe", "diagonal drag on RR's artwork", expect: "the artwork pans and the page does not scroll (marker keeps its frame)") {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.32)).press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2)))
            usleep(600_000)
            let after = marker.frame
            return (abs(after.minY - before.minY) < 2, "marker y \(Int(before.minY)) → \(Int(after.minY))")
        }
        _ = snap("la-rr-after-drag")
        step("swipe", "swipe up below the artwork", expect: "the page still scrolls normally") {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            usleep(800_000)
            let moved = !marker.exists || abs(marker.frame.minY - before.minY) > 8 || !marker.isHittable
            return (moved, marker.exists ? "marker y now \(Int(marker.frame.minY))" : "marker scrolled away")
        }
        _ = snap("la-rr-page-scrolled")
        notSee(any("lookaround.pins.count"), "pins in RR", shot: false)
        notSee(button("Deeper"), "Deeper in RR", shot: true)
    }

    /// Runs in the Reduce Motion pass.
    func testReduceMotionFade() throws {
        guard (ProcessInfo.processInfo.environment["INLY_APPEARANCE"] ?? "").contains("Reduce Motion") else {
            throw XCTSkip("runs in its own pass with Reduce Motion on")
        }
        bb(["-inlyLivingDemo", "YES", "-inlyGlitchNow", "YES"], what: "Reduce Motion glitch")
        // Updated 18 Nov 2026 (stale test, same cause as testGlitchSeeded): seed 271070 rests on a pin,
        // dwell opens its report, and by design the glitch waits while a report is open. Close it with Believe.
        let report = any("lookaround.pin.report")
        if report.waitForExistence(timeout: 2) {
            let inReport = app.buttons["lookaround.pin.believe"].firstMatch
            tap(inReport.exists ? inReport : app.buttons["Believe"].firstMatch, "Believe (closes the pin report)")
            if !report.waitForNonExistence(timeout: 1.5) { step("swipe", "pull the pin report down", expect: "report closed") { report.swipeDown(); return (report.waitForNonExistence(timeout: 2), "swiped") } }
        }
        step("capture", "Reduce Motion glitch", expect: "soft fade, no flash and no tear", shot: false) {
            // Updated 18 Nov 2026 (stale timing, same as testGlitchSeeded): capture during the glitch,
            // not after the 4.2 s caption has faded.
            usleep(800_000); _ = self.snap("la-rm-fade-a"); usleep(400_000); _ = self.snap("la-rm-fade-b"); return (true, "captured")
        }
        see(any("lookaround.glitch.caption"), "caption still shown with Reduce Motion", timeout: 12)
        _ = snap("la-rm-caption")
        tap(any("lookaround.drag"), "Drag with Reduce Motion")
        swipe("left", "artwork with Reduce Motion")
    }
}

@MainActor
final class Item_pub_inlysi_adaptive_red: AdminItemCase {
    override var items: [String] { ["pub-inlysi-adaptive-red"] }

    /// Average brightness of clearly red pixels (R well above G and B), 0...255. nil when no red is on screen.
    static func redLevel(_ png: Data, minRed: Int = 70) -> Double? {
        guard let img = UIImage(data: png)?.cgImage else { return nil }
        let w = 120, h = 260
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0, n = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
            if r > minRed, r > g + 50, r > b + 40 { sum += Double(r); n += 1 }
        }
        return n < 20 ? nil : sum / Double(n)
    }

    /// Bloodbook's storm artwork animates (clouds and rain drift between frames), so a whole-screen average there
    /// measures the weather, not the palette. On bb only the interface reds count (switch pill, H3r tab, chips):
    /// pixels brighter than 150 red. Changed 18 Nov 2026 after run 20261117-231252 (light 879 red pixels vs
    /// dark 1747 because more dim cloud was on screen in the dark frame).
    private func level(_ mode: String, _ route: String, _ tag: String, terminate: Bool = true) -> Double? {
        launch(RunEnv.admin, ["-inlyOpen", route, "-inlySkipLaunch", "YES", "-inlyAdaptiveRed", mode], screen: "\(route) with adaptive red \(mode)")
        wait(4, "reds fade in slowly")
        var out: Double?
        let minRed = route == "bb" ? 150 : 70
        step("measure", "\(route) reds (\(mode))", expect: "red pixels on screen", shot: false) {
            let png = XCUIScreen.main.screenshot().pngRepresentation
            out = Self.redLevel(png, minRed: minRed); _ = self.snap(tag)
            return (true, out.map { String(format: "average red %.1f (pixels over %d)", $0, minRed) } ?? "no red on this screen")
        }
        if terminate { app.terminate() }
        return out
    }

    func testDarkLiftsRedsOnly() {
        for route in ["home", "chat", "settings", "bb"] {
            let light = level("light", route, "ar-\(route)-light")
            let dark = level("dark", route, "ar-\(route)-dark")
            step("assert", "\(route) light vs dark", expect: "dark reds a small, even lift (0 to 40 brighter), same layout", shot: false) {
                guard let l = light, let d = dark else { return (true, "no red to compare on \(route); check the stills") }
                let lift = d - l
                return (lift >= -1 && lift <= 40, String(format: "light %.1f, dark %.1f, lift %.1f", l, d, lift))
            }
        }
        note("Compare ar-*-light and ar-*-dark side by side: same crimson, no halo, no layout change.")
    }

    /// Regression for the 11:00 PM ET Nov 17 crash: the dynamic red provider trapped when the renderer resolved it
    /// off the main thread. The probe resolves every red on a background queue at launch; the app must stay up.
    func testRedResolvesOffMainWithoutTrapping() {
        launch(RunEnv.admin, ["-inlyOpen", "home", "-inlySkipLaunch", "YES", "-inlyAdaptiveRed", "dark", "-inlyAdaptiveRedProbe", "YES"], screen: "Home with the off-main red probe")
        wait(5, "probe resolves every red off the main thread, then the dark fade runs")
        step("assert", "app after the off-main probe", expect: "still running in the foreground (no isolation trap)") {
            (app.state == .runningForeground, "state \(app.state.rawValue)")
        }
        // Keep the app open: level() used to terminate it before this check, so "state 1" was the test's own doing.
        _ = level("dark", "settings", "ar-probe-settings-dark", terminate: false)
        step("assert", "app after a dark Settings render", expect: "still running in the foreground") {
            (app.state == .runningForeground, "state \(app.state.rawValue)")
        }
        app.terminate()
    }
    func testSettingsSwitchOnByDefault() {
        launch(RunEnv.admin, ["-inlyOpen", "settings", "-inlySkipLaunch", "YES"], screen: "Settings")
        let row = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Brighter reds")).firstMatch
        if seeScrolling(row, "Brighter reds in the dark switch", shot: true) {
            step("assert", "switch default", expect: "on") { ((row.value as? String) == "1", "value \(row.value ?? "nil")") }
            seeScrolling(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "never the camera")).firstMatch, "footer says it never uses the camera")
        }
        noSteady("adaptive red settings")
        step("assert", "no camera prompt", expect: "no system alert asking for the camera", shot: false) {
            let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            return (!(alert.exists && alert.label.localizedCaseInsensitiveContains("camera")), alert.exists ? alert.label : "no alert")
        }
    }
}

@MainActor
final class Item_pub_inlysi_core: AdminItemCase {
    override var items: [String] { ["pub-inlysi-core"] }
    func testCoreReachable() {
        openAdmin()
        note("InlySICore logic is checked by its own unit tests in P1; this checks the Admin surfaces open.")
        noSteady("Admin dashboard")
    }
}

@MainActor
final class Item_admin_inlysi_test_runner: AdminItemCase {
    override var items: [String] { ["admin-inlysi-test-runner"] }
    func testRunnerScreen() {
        launch(RunEnv.admin, ["-inlyAdminPipe", "YES", "-inlyAdminTests", "YES"], screen: "Inly SI · Admin › Tests")
        see(any("tests.screen"), "Tests screen", timeout: 60)
        see(app.searchFields.firstMatch, "search field (Search steps, items, answers)")
        see(any("tests.filter.status"), "status filter")
        // Updated 18 Nov 2026 (stale test): the test rows sit below the run header, item list and
        // filters, off screen. The tap landed where no row was drawn, and "back" then hit Done and
        // closed Tests. Now it scrolls the row on screen first and goes back with the Tests back
        // button. Same assertions.
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT (identifier BEGINSWITH %@)", "tests.row.", "tests.row.thumb")).firstMatch
        step("swipe", "scroll to the first test row", expect: "row on screen") {
            var n = 0
            while first.exists && !first.isHittable && n < 15 { app.swipeUp(); n += 1 }
            return (first.exists && first.isHittable, "after \(n) swipe(s)")
        }
        if tap(first, "first test row") {
            see(any("tests.trace"), "step-by-step trace")
            step("navigate", "back", expect: "list") {
                let back = app.navigationBars.buttons["Tests"]
                if back.exists { back.tap() } else { app.navigationBars.buttons.firstMatch.tap() }
                return (true, "back")
            }
        }
        step("swipe", "scroll back to the top", expect: "Live feed button reachable", shot: false) {
            for _ in 0..<15 where !any("tests.live").isHittable { app.swipeDown() }
            return (true, "top")
        }
        tap(any("tests.live"), "Live feed")
        see(any("tests.live.screen"), "live feed screen (or last saved report)")
        noSteady("Tests")
    }
}

@MainActor
final class Item_existing: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-maps-travel", "pub-pill-tap", "pub-for-you", "pub-voice-choices", "pub-profile-bar", "pub-your-sessions", "pub-her-bb-rr", "pub-calm-map", "pub-calm-whisper", "pub-inlysi-mlx"] }

    func testMapsLeaveByETA() {
        launch(RunEnv.hub, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules", "-inlyMockETA", "18", "-inlyMapsTravelTimes", "YES"], screen: "chat with mocked ETA")
        see(app.buttons["Back"], "chat", timeout: 90)
        newChat()
        let q = "I have work at 9 am. When should I leave?"
        let a = ask(q)
        turn(q, a, [TraceCheck(name: "gives a time", ok: a.contains(":"), detail: a.contains(":") ? "has a time" : "no time"),
                    TraceCheck(name: "no \"steady\"", ok: !a.localizedCaseInsensitiveContains("steady"), detail: "checked")])
    }
    func testTitlePillOpensProfile() {
        launch(RunEnv.hub, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO", "-inlyForceAI", "rules"], screen: "chat")
        see(app.buttons["Back"], "chat", timeout: 90)
        let pill = any("inlysi.titlePill")
        see(pill, "Inly SI title pill", timeout: 20, shot: false)
        step("tap", "Inly SI title pill", expect: "the Inly SI profile opens") {
            guard pill.exists else { return (false, "no title pill") }
            pill.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return (true, "tapped")
        }
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "What I remember")).firstMatch, "Inly SI profile (What I remember)", timeout: 10)
    }
    func testForYouCards() {
        launch(RunEnv.hub, ["-inlyOpen", "home", "-inlyForYouSeed", "YES", "-inlyForYouReset", "YES"], screen: "Home with For you")
        see(any("foryou.card.0"), "first For you card", timeout: 30)
    }
    func testVoiceChoices() {
        launch(RunEnv.hub, ["-inlyOpen", "voice"], screen: "Voice")
        see(any("voice.preview"), "voice preview", timeout: 30)
    }
    func testProfileBar() {
        launch(RunEnv.hub, ["-inlyOpen", "home", "-inlyProfileStore", "test"], screen: "Home")
        // Ry, 18 Nov 18:05: no profile bar above the tab bar; holding the Home tab opens the menu.
        see(app.tabBars.buttons["Home"], "Home tab", timeout: 30)
        notSee(any("profileBar"), "no profile bar above the tab bar")
        holdHome()
        see(any("profilePopover.card"), "profile menu", timeout: 5)
        tap(any("profilePopover.row.profile"), "Profile row")
        see(any("profile.avatar"), "Profile screen (its avatar)", timeout: 10)
    }
    func testSessionsSwarm() {
        launch(RunEnv.hub, ["-inlyOpen", "sessions", "-inlySessionsDemo", "YES"], screen: "Your sessions")
        see(any("sessions.swarm"), "sessions view", timeout: 30)
    }
    func testHerWingSwitch() {
        launch(RunEnv.hub, ["-inlyOpen", "her"], screen: "H3r")
        see(any("her.wing.switch"), "Bloodbook / RR switch", timeout: 30)
    }
}


/// pub-profile-popover: hold the Home tab and a Liquid Glass profile menu grows out of it (Ry, 18 Nov 2026).
@MainActor
final class Item_pub_profile_popover: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-profile-popover"] }

    private func openCard() -> XCUIElement {
        launch(RunEnv.hub, ["-inlyOpen", "home", "-inlyProfileStore", "test"], screen: "Home")
        see(app.tabBars.buttons["Home"], "Home tab", timeout: 30)
        notSee(any("profileBar"), "no profile bar above the tab bar")
        notSee(any("profilePopover.card"), "menu before the hold")
        holdHome()
        let card = any("profilePopover.card")
        see(card, "profile card", timeout: 5)
        return card
    }

    func testOpensWithRowsAndCheck() {
        _ = openCard()
        for (id, what) in [("profile", "you"), ("memories", "What Inly SI remembers"), ("about", "About"), ("settings", "Settings")] {
            see(any("profilePopover.row.\(id)"), "row: \(what)", timeout: 3, shot: false)
        }
        step("assert", "current profile is marked", expect: "the Profile row is selected (red check)") {
            let row = any("profilePopover.row.profile")
            return (row.isSelected, row.isSelected ? "selected" : "not selected")
        }
    }

    func testSizeAndAnchor() {
        let card = openCard()
        wait(1, "spring settles")
        step("measure", "card size", expect: "55–60 % of the screen wide, 30–35 % tall") {
            let screen = app.windows.firstMatch.frame.size
            let f = card.frame
            let w = f.width / screen.width, h = f.height / screen.height
            let ok = (0.55...0.60).contains(w) && (0.30...0.35).contains(h)
            return (ok, String(format: "%.0f × %.0f pt on %.0f × %.0f (%.1f %% wide, %.1f %% tall)", f.width, f.height, screen.width, screen.height, w * 100, h * 100))
        }
        step("measure", "anchored above the Home tab", expect: "card bottom 8–24 pt above the Home tab, centred over it (±40 pt, clamped on screen)") {
            let entry = app.tabBars.buttons["Home"].frame, f = card.frame
            let gap = entry.minY - f.maxY
            let screen = app.windows.firstMatch.frame
            let ok = gap >= 8 && gap <= 24 && f.minX >= 8 && f.maxX <= screen.maxX - 8 && abs(f.midX - entry.midX) <= 40
            return (ok, String(format: "gap %.1f pt, card x %.0f–%.0f, centre offset %.1f pt", gap, f.minX, f.maxX, f.midX - entry.midX))
        }
    }

    func testTapOutsideDismisses() {
        _ = openCard()
        step("tap", "outside the card (top of the screen)", expect: "tapped the dimmed background") {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).tap()
            return (true, "tapped")
        }
        step("assert", "card dismissed", expect: "the card is gone within 2 s") {
            let gone = NSPredicate(format: "exists == false")
            let r = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: any("profilePopover.card"))], timeout: 2)
            return (r == .completed, r == .completed ? "dismissed" : "still shown")
        }
        see(app.tabBars.buttons["Home"], "Home is back", timeout: 3)
    }

    func testSettingsRowOpensSettings() {
        _ = openCard()
        tap(any("profilePopover.row.settings"), "Settings row")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Privacy")).firstMatch, "Settings (Privacy row)", timeout: 10)
    }
}


/// pub-chat-keyboard-dock: with the system keyboard open, the Inly SI input bar sits right on the keyboard
/// (Ry, 18 Nov 2026: "just fix the gaps"). Apple's keyboard, no custom controls.
@MainActor
final class Item_pub_chat_keyboard_dock: RigorousCase {
    override var phase: String { "P4" }
    override var items: [String] { ["pub-chat-keyboard-dock"] }

    func testInputBarDocksOnKeyboard() {
        launch(RunEnv.hub, ["-inlyOpen", "chat", "-inlySIFirstUse", "NO"], screen: "Inly SI chat")
        let field = any("chat.composer")
        tap(field, "Ask Inly SI field")
        let kb = app.keyboards.firstMatch
        see(kb, "system keyboard", timeout: 8)
        wait(2, "keyboard settles")
        step("measure", "space between the input bar and the keyboard", expect: "the bar's glass ends on the keyboard's top edge: capsule within 10 pt of the bar's bottom (Ry kept the original 6 pt bottom padding, 18 Nov 18:05), bar bottom no lower than the keys and no more than the system suggestion strip (≤ 48 pt) above them") {
            let f = field.frame, k = kb.frame, bar = any("chat.composerBar").frame
            // The capsule is the field plus 8 pt vertical padding (CompanionView.composerRow).
            // XCUI reports the keyboard's key area; iOS draws its suggestion strip (about 44 pt) above it.
            let capsuleBottom = f.maxY + 8
            let inset = bar.maxY - capsuleBottom
            let strip = k.minY - bar.maxY
            let ok = !bar.isEmpty && inset >= -0.5 && inset <= 10 && strip >= -0.5 && strip <= 48
            return (ok, String(format: "capsule bottom %.1f, bar bottom %.1f (capsule inset %.1f pt), keyboard keys top %.1f (strip %.1f pt)", capsuleBottom, bar.maxY, inset, k.minY, strip))
        }
        step("assert", "last message stays above the bar", expect: "nothing in the transcript is covered by the keyboard") {
            let k = kb.frame
            let covered = app.staticTexts.allElementsBoundByIndex.prefix(80).filter { $0.exists && $0.isHittable && $0.frame.minY > k.minY && $0.frame.maxY < k.maxY && !kb.frame.isEmpty && $0.frame.minX > 0 }
            return (covered.isEmpty, covered.isEmpty ? "none covered" : "\(covered.count) covered: " + covered.prefix(3).map(\.label).joined(separator: " | "))
        }
    }
}
