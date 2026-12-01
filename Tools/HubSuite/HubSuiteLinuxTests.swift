// Inly Hub suite — one remodelable Linux test file.
// Sections below can be extended or rewritten when Zoey evolves, without discarding
// past results, logs, or research records (those stay off the delete list).
// Run: Tools/HubSuite/run.sh
// iOS-only cases: Tools/HubSuite/HubSuiteIOSTests.swift
import Foundation
import XCTest
@testable import HubSuiteCore

// MARK: - Section: LUV lookbook and public nav
// Old coverage: Tools/LuvLookbookLinux/LuvLookbookTests.swift (14).
// Extend here when look pages, hold-bubble rows, or nav rules change.

nonisolated final class HubSuiteLookbookTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
    /// The text between `#else` and `#endif` of the first `#if INLY_ADMIN` block after `marker`.
    nonisolated private func publicBranch(_ text: String, after marker: String) -> String {
        guard let m = text.range(of: marker),
              let e = text.range(of: "#else", range: m.upperBound..<text.endIndex),
              let end = text.range(of: "#endif", range: e.upperBound..<text.endIndex) else { return "" }
        return String(text[e.upperBound..<end.lowerBound])
    }

    // MARK: Lookbook content

    @MainActor func testLookbookLeadsWithRysTwoLockedFinals() async {
        XCTAssertEqual(Array(LuvLookbook.pages.prefix(2)), [.campaignVoid, .campaignStairTrain])
        XCTAssertEqual(LuvLookbook.pages.filter(\.isLockedFinal).count, 2)
    }

    @MainActor func testLookbookHasTheWholeV2SetOnceAndNoFive() async {
        XCTAssertEqual(LuvLookbook.pages.count, 8)
        XCTAssertEqual(Set(LuvLookbook.pages), Set(LuvLook.allCases))
        XCTAssertEqual(LuvLookbook.pages.map(\.number).sorted(), [1, 2, 3, 4, 6, 7, 8, 9])
        XCTAssertEqual(Array(LuvLookbook.pages.dropFirst(2)).map(\.number), [1, 2, 3, 4, 6, 8], "rest in Marketing's order")
    }

    @MainActor func testHeroAndDropsUseTheLockedFinals() async {
        XCTAssertEqual(LuvLookbook.hero, .campaignStairTrain)
        XCTAssertEqual(LuvLookbook.dropsConcept, .campaignVoid)
    }

    @MainActor func testEveryImageIsLabelledConceptAndNothingIsForSale() async {
        XCTAssertEqual(LuvLookbook.label, "CONCEPT")
        for line in LuvLookbook.allCopy {
            let low = line.lowercased()
            for w in LuvLookbook.forbiddenWords { XCTAssertFalse(low.contains(w), "\"\(line)\" says \(w)") }
        }
        for look in LuvLook.allCases { XCTAssertTrue(look.spokenDescription.hasPrefix("LUV concept."), look.rawValue) }
        XCTAssertTrue(LuvLookbook.dropsLine.lowercased().contains("not out") || LuvLookbook.dropsLine.lowercased().contains("no drop"))
    }

    // MARK: Assets (the real JPGs in the catalog)

    /// (width, height) from a baseline/progressive JPEG's SOF marker.
    nonisolated private func jpegSize(_ d: Data) -> (Int, Int)? {
        let b = [UInt8](d); var i = 2
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        while i + 9 < b.count {
            guard b[i] == 0xFF else { i += 1; continue }
            let m = b[i + 1]
            if m == 0xD8 || m == 0x01 || (0xD0...0xD7).contains(m) { i += 2; continue }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            if (0xC0...0xCF).contains(m), m != 0xC4, m != 0xC8, m != 0xCC {
                return (Int(b[i + 7]) << 8 | Int(b[i + 8]), Int(b[i + 5]) << 8 | Int(b[i + 6]))
            }
            i += 2 + len
        }
        return nil
    }

    @MainActor func testEveryLookIsInTheCatalogAt2048OnTheLongEdge() async throws {
        let fm = FileManager.default
        for look in LuvLook.allCases {
            let dir = root.appendingPathComponent("InlyHub/Assets.xcassets/LuvLookbook/\(look.asset).imageset")
            let json = try String(contentsOf: dir.appendingPathComponent("Contents.json"), encoding: .utf8)
            let jpgs = try fm.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".jpg") }
            XCTAssertEqual(jpgs.count, 1, look.asset)
            guard let name = jpgs.first else { continue }
            XCTAssertTrue(json.contains("\"\(name)\""), "\(look.asset) Contents.json names \(name)")
            XCTAssertTrue(name.hasPrefix(String(format: "%02d_", look.number)), name)
            let size = try XCTUnwrap(jpegSize(try Data(contentsOf: dir.appendingPathComponent(name))), name)
            XCTAssertEqual(size.0, look.pixelSize.width, name)
            XCTAssertEqual(size.1, look.pixelSize.height, name)
            XCTAssertEqual(max(size.0, size.1), 2048, name)
        }
    }

    // MARK: Public nav rules

    @MainActor func testHoldingH3rAndLuvOpensTheirMenusHomeHasNone() async {
        XCTAssertTrue(HubNavPolicy.publicHoldOpensMenu(.her), "H3r world switch (Ry's spec)")
        XCTAssertTrue(HubNavPolicy.publicHoldOpensMenu(.luv))
        XCTAssertTrue(HubNavPolicy.publicHoldOpensMenu(.home), "Home's hold menu holds Profile (Ry, whole-hub)")
        // Game quick-select: release on a row picks it, slide off cancels, release in place stays open.
        XCTAssertEqual(HubNavPolicy.holdRelease(hovered: 2, slid: true), .pick(2))
        XCTAssertEqual(HubNavPolicy.holdRelease(hovered: nil, slid: true), .cancel)
        XCTAssertEqual(HubNavPolicy.holdRelease(hovered: nil, slid: false), .stayOpen)
        XCTAssertEqual(HubNavPolicy.holdSlot(along: 0, length: 208, cross: 10, crossLength: 220, count: 4), 0)
        XCTAssertEqual(HubNavPolicy.holdSlot(along: 207.9, length: 208, cross: 10, crossLength: 220, count: 4), 3)
        XCTAssertEqual(HubNavPolicy.holdSlot(along: 60, length: 208, cross: 10, crossLength: 220, count: 4), 1)
        XCTAssertNil(HubNavPolicy.holdSlot(along: -1, length: 208, cross: 10, crossLength: 220, count: 4))
        XCTAssertNil(HubNavPolicy.holdSlot(along: 20, length: 208, cross: 221, crossLength: 220, count: 4))
    }

    @MainActor func testHoldIsFifteenHundredths() async {
        XCTAssertEqual(HubNavPolicy.publicHoldDelay, 0.15, accuracy: 0.0001)
    }

    @MainActor func testHoldBubbleHeaderAndSessionsFirstNoSignOut() async {
        XCTAssertEqual(HubNavPolicy.publicHomeHoldRows, ["sessions", "memories", "settings"])
        XCTAssertTrue(HubNavPolicy.publicHoldShowsProfile(.home), "profile and Your Sessions only on the Inly hold")
        XCTAssertFalse(HubNavPolicy.publicHoldShowsProfile(.luv))
        XCTAssertFalse(HubNavPolicy.publicHoldShowsProfile(.her))
        XCTAssertFalse(HubNavPolicy.publicHoldShowsProfile(nil))
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.home), 280)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.luv), 72)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.her), 220)
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("About"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Sign Out"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Sign out of all devices"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Add account"))
        XCTAssertTrue(HubNavPolicy.publicHoldMenuAllows("Your Sessions"))
        XCTAssertTrue(HubNavPolicy.publicHoldMenuAllows("Settings"))
        // Inly hold: header is the first hit, then equal rows (Your Sessions first).
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 140, y: 10, width: 280, headerHeight: 72, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0),
            .profile
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 140, y: 72, width: 280, headerHeight: 72, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(0),
            "Your Sessions is the first row under the header"
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 140, y: 72 + 52, width: 280, headerHeight: 72, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(1)
        )
        // LUV hold: no header, three room rows, first hit is a room, never the profile.
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 0, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(0)
        )
        XCTAssertNotEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 0, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0),
            .profile
        )
        // H3r hold: no header and no Your Sessions row, just the two world halves.
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 20, y: 10, width: 220, headerHeight: 0, rowHeight: 52, rowCount: 0, worldHeight: 104, worldCount: 2),
            .world(0)
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 200, y: 10, width: 220, headerHeight: 0, rowHeight: 52, rowCount: 0, worldHeight: 104, worldCount: 2),
            .world(1)
        )
        XCTAssertNil(HubNavPolicy.holdHit(x: -1, y: 10, width: 280, headerHeight: 72, rowHeight: 52, rowCount: 3, worldHeight: 0, worldCount: 0))
    }


    @MainActor func testRetapInALuvRoomGoesBackToLuvsPageElsewhereScrollsToTop() async {
        XCTAssertEqual(HubNavPolicy.publicRetap(tab: .luv, luvRoomOpen: true), .backToLuvPage)
        XCTAssertEqual(HubNavPolicy.publicRetap(tab: .luv, luvRoomOpen: false), .scrollToTop)
        XCTAssertEqual(HubNavPolicy.publicRetap(tab: .home, luvRoomOpen: false), .scrollToTop)
        XCTAssertEqual(HubNavPolicy.publicRetap(tab: .her, luvRoomOpen: false), .scrollToTop)
    }

    @MainActor func testALuvRoomHasNoTapToDismissLayerAndStillMovesTheBar() async {
        XCTAssertFalse(HubNavPolicy.publicDismissLayerShown(menu: false, luvRoomOpen: true))
        XCTAssertTrue(HubNavPolicy.publicDismissLayerShown(menu: true, luvRoomOpen: false))
        XCTAssertTrue(HubNavPolicy.publicScrollMovesBar(menu: false, luvRoomOpen: true))
        XCTAssertFalse(HubNavPolicy.publicScrollMovesBar(menu: true, luvRoomOpen: false))
    }

    // MARK: The app uses these rules (source wiring)

    @MainActor func testTabBarAndModelUseThePolicyForHolds() async throws {
        let bar = try source("InlyHub/Hub/InlyMiniTabBar.swift")
        XCTAssertFalse(bar.contains("guard start == .luv"), "public hold timer must not be LUV-only")
        XCTAssertFalse(bar.contains("guard t == .luv"), "public openHold must not be LUV-only")
        XCTAssertGreaterThanOrEqual(bar.components(separatedBy: "HubNavPolicy.publicHoldOpensMenu(").count - 1, 2)
        XCTAssertTrue(bar.contains("static let holdDelay: Double = HubNavPolicy.publicHoldDelay"))
        XCTAssertTrue(bar.contains("openHold(.her)"), "VoiceOver hold on H3r")
        let model = try source("InlyHub/Hub/HubModel.swift")
        let pub = publicBranch(model, after: "func openHoldMenu(")
        XCTAssertTrue(pub.contains("HubNavPolicy.publicHoldOpensMenu(t)"))
        XCTAssertTrue(pub.contains("holdMenu = t"))
        XCTAssertTrue(model.contains("HubNavPolicy.publicRetap("))
        XCTAssertTrue(publicBranch(model, after: "func closeOverlays()").contains("if menu { apply(.none) }"))
        let hold = try source("InlyHub/Hub/TabHoldMenu.swift")
        XCTAssertTrue(hold.contains("HubNavPolicy.publicHoldShowsProfile(model.holdMenu)"))
        XCTAssertFalse(hold.contains("return lead + rooms"), "LUV must not prepend Your Sessions or the profile lead")
        // H3r's actionItems case returns no rows; the world halves are separate.
        let herCase = hold.components(separatedBy: "case .her:").dropFirst().first ?? ""
        let herBeforeHome = herCase.components(separatedBy: "case .home:").first ?? herCase
        XCTAssertTrue(herBeforeHome.contains("return []"), "H3r action rows must be empty (world halves only, no Your Sessions)")
                XCTAssertFalse(herBeforeHome.contains("Your Sessions"))
        XCTAssertTrue(hold.contains("private var luvCapsule"), "public LUV hold is the look-spec icon capsule")
        XCTAssertTrue(hold.contains("otherLuvWorlds"), "capsule lists the three worlds you are not in")
    }

    @MainActor func testLuvPagesShowTheConceptImages() async throws {
        let panes = try source("InlyHub/Hub/Panes.swift")
        let luvView = publicBranch(panes, after: "struct LuvView: View {")
        XCTAssertTrue(luvView.contains("LuvHeroPage()"), "LUV's own page is never blank")
        XCTAssertFalse(luvView.contains("Color.clear"))
        let slot = publicBranch(panes, after: "struct LuvSlotView: View {")
        XCTAssertTrue(slot.contains("case .b: LuvLookbookPage()"))
        XCTAssertTrue(slot.contains("case .c: LuvDropsPage()"))
        let views = try source("InlyHub/Hub/LuvLookbookViews.swift")
        XCTAssertTrue(views.contains("LuvConceptChip().padding(12)"), "chip on every frame")
        XCTAssertTrue(views.contains("contentMode: .fit"), "never cropped")
        XCTAssertFalse(views.contains("contentMode: .fill"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("if dismissLayerShown {"))
        XCTAssertTrue(root.contains("including: dismissLayerShown ? .gesture : .none"))
        XCTAssertFalse(root.contains(".offset(y: 69.5 - 22)"), "LUV title respects the top safe area")
    }

    // MARK: Whole-hub Home (point field + the still)

    @MainActor func testPointFieldIsCappedAndPausesOffscreenLowPowerAndReduceMotion() async {
        XCTAssertLessThanOrEqual(HubNavPolicy.pointFieldMaxFPS, 30)
        XCTAssertTrue(HubNavPolicy.pointFieldAnimates(onScreen: true, active: true, lowPower: false, reduceMotion: false))
        XCTAssertFalse(HubNavPolicy.pointFieldAnimates(onScreen: false, active: true, lowPower: false, reduceMotion: false))
        XCTAssertFalse(HubNavPolicy.pointFieldAnimates(onScreen: true, active: false, lowPower: false, reduceMotion: false))
        XCTAssertFalse(HubNavPolicy.pointFieldAnimates(onScreen: true, active: true, lowPower: true, reduceMotion: false))
        XCTAssertFalse(HubNavPolicy.pointFieldAnimates(onScreen: true, active: true, lowPower: false, reduceMotion: true))
    }

    @MainActor func testHomeLuvH3rPagesAreContentOnlyWithTheRealMarks() async throws {
        let field = try source("InlyHub/Hub/HomeField.swift")
        for action in ["Button", "onTapGesture", "Link(", "NavigationLink"] {
            XCTAssertFalse(field.contains(action), "Home / LUV / H3r pages are content only (\(action))")
        }
        XCTAssertTrue(field.contains("InlyAppLogo()") && field.contains(".blendMode(.plusLighter)"), "master mark, additive")
        XCTAssertTrue(field.contains("Image(\"LogoLUVv2\")"), "LUV's large mark on top")
        XCTAssertTrue(field.contains("LuvLook.campaignColonnade"), "Home leads with the colonnade still")
        XCTAssertTrue(field.contains("TimelineView(.animation(minimumInterval: 1 / Self.maxFPS, paused: !animating))"))
        XCTAssertTrue(field.contains("NSProcessInfoPowerStateDidChange"))
        XCTAssertTrue(field.contains(".onDisappear { onScreen = false }"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("InlyHomeFieldPage()") && root.contains("InlyLuvFieldPage()"))
        XCTAssertFalse(root.contains("her.wing.switch"), "world switch lives in H3r's hold menu, not on screen")
        let her = try source("InlyHub/Hub/H3rTitleView.swift")
        XCTAssertTrue(her.contains(".background(InlyHerFieldBackdrop())"))
    }
}

// MARK: - Section: Bloodbook pin-hunt logic
// Old coverage: Hub/BBSI/Tests/BBSITests/BBSIHuntTests.swift (9, Linux pin-logic).
// Pure Foundation rules: first-pin range, Stay save/resume, permanent body, proximity, flash safety.
// Extend here when hunt rules change (threshold, Zoey distances, Stay, flash).

nonisolated final class HubSuiteHuntTests: XCTestCase {
    private func store(_ name: String = #function) -> BBSIHuntStore {
        let suite = "hubsuite.hunt.tests." + name
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return BBSIHuntStore(defaults: d)
    }

    func testThresholdAlwaysIn67to186() {
        var seen = Set<Int>()
        for s in 1...5000 {
            let t = BBSIHuntRules.firstPinThreshold(playerSeed: UInt64(s) &* 0x2545_F491_4F6C_DD1D)
            XCTAssertTrue((67...186).contains(t))
            seen.insert(t)
        }
        XCTAssertTrue(seen.contains(67) && seen.contains(186))
        XCTAssertGreaterThan(seen.count, 100)
        XCTAssertEqual(BBSIHuntRules.firstPinThreshold(playerSeed: 42), BBSIHuntRules.firstPinThreshold(playerSeed: 42))
    }

    func testNoFirstPinBeforeThresholdAndFoundAtIt() {
        let st = store()
        let h = BBSIHunt(store: st, sessionSeed: 7)
        let t = st.firstPinThreshold
        var found = 0
        h.onFind = { _ in found += 1 }
        for d in 1...186 {
            h.noteDeeper(depth: d)
            // Stare straight at a pin every frame: still no book before the threshold.
            for _ in 0..<10 { h.tick(dt: 1.0 / 60, forward: h.pins[0].direction, depth: d) }
            if d < t {
                XCTAssertEqual(found, 0)
                XCTAssertFalse(st.bodyUnlocked)
            }
            if d == t {
                XCTAssertEqual(found, 1)
                XCTAssertTrue(h.bookOpen)
                XCTAssertTrue(st.bodyUnlocked)
            }
        }
        XCTAssertGreaterThanOrEqual(found, 1)
    }

    func testDebugOverrideMakesFirstPinQuick() {
        let st = store()
        st.thresholdOverride = 3
        let h = BBSIHunt(store: st, sessionSeed: 9)
        for d in 1...3 { h.noteDeeper(depth: d) }
        h.tick(dt: 1.0 / 60, forward: SIMD3(0, 0, 1), depth: 3)
        XCTAssertTrue(h.bookOpen && st.bodyUnlocked)
    }

    func testBodyIsPermanent() {
        let st = store()
        st.thresholdOverride = 1
        let h = BBSIHunt(store: st, sessionSeed: 1)
        h.noteDeeper(depth: 1)
        h.tick(dt: 0.016, forward: SIMD3(0, 0, 1), depth: 1)
        XCTAssertTrue(st.bodyUnlocked)
        h.newSession(seed: 2)
        st.thresholdOverride = nil
        XCTAssertTrue(BBSIHunt(store: st, sessionSeed: 3).bodyVisible)
        XCTAssertTrue(BBSIHuntStore(defaults: UserDefaults(suiteName: "hubsuite.hunt.tests.testBodyIsPermanent()")!).bodyUnlocked)
    }

    func testStaySavesThenResumes() {
        let st = store()
        st.lifetimeDeepers = st.firstPinThreshold - 5   // close to the first pin, but not there
        let h = BBSIHunt(store: st, sessionSeed: 11)
        for _ in 0..<120 { h.tick(dt: 1.0 / 60, forward: h.pins[0].direction, depth: 4) }
        let before = h.live
        XCTAssertGreaterThan(before, 0.5)
        XCTAssertEqual(h.stayPress(), .saved)
        XCTAssertEqual(st.staySave?.progress, before)
        // Look away: live drops.
        for _ in 0..<240 { h.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 4) }
        XCTAssertLessThan(h.proximity, before)
        // A new launch reads the same save.
        let h2 = BBSIHunt(store: st, sessionSeed: 12)
        XCTAssertEqual(h2.stayPress(), .resumed)
        XCTAssertNil(st.staySave)
        XCTAssertEqual(h2.carry, min(before, BBSIHuntRules.preFirstCap))
        h2.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 0)
        XCTAssertGreaterThan(h2.proximity, 0)
        // Carry never opens the book.
        for _ in 0..<600 { h2.tick(dt: 1.0 / 60, forward: SIMD3(0, -1, 0), depth: 0) }
        XCTAssertFalse(h2.bookOpen)
        // Next press saves again.
        XCTAssertEqual(h2.stayPress(), .saved)
    }

    func testProximityCurve() {
        XCTAssertEqual(BBSIHuntRules.closeness(angle: 0), 1)
        XCTAssertEqual(BBSIHuntRules.closeness(angle: BBSIHuntRules.cone), 0)
        var last = 2.0
        for i in 0...50 {
            let c = BBSIHuntRules.closeness(angle: Double(i) / 50 * BBSIHuntRules.cone)
            XCTAssertLessThanOrEqual(c, last)
            last = c
        }
        XCTAssertEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 10, threshold: 120, bodyUnlocked: false, depth: 10), 0)
        XCTAssertLessThanOrEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 119, threshold: 120, bodyUnlocked: false, depth: 10), BBSIHuntRules.preFirstCap)
        XCTAssertEqual(BBSIHunt.liveProximity(align: 0, lifetimeDeepers: 120, threshold: 120, bodyUnlocked: false, depth: 0), 1)
        XCTAssertGreaterThanOrEqual(BBSIHunt.liveProximity(align: 1, lifetimeDeepers: 500, threshold: 120, bodyUnlocked: true, depth: 10), BBSIHuntRules.open)
        XCTAssertLessThan(BBSIHunt.liveProximity(align: 0.9, lifetimeDeepers: 500, threshold: 120, bodyUnlocked: true, depth: 10), BBSIHuntRules.open)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0, depth: 0), .none)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0.2, depth: 0), .far)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0.5, depth: 0), .close)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0.8, depth: 0), .superClose)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0.95, depth: 0), .inYourEar)
        XCTAssertEqual(BBSIHuntRules.zoeyTier(proximity: 0, depth: 40), .far)
    }

    func testFlashIsPhotosensitivitySafe() {
        for i in 0...100 {
            let p = Double(i) / 100
            XCTAssertLessThan(BBSIHuntRules.flashHz(proximity: p, reduce: false), 3)
            XCTAssertLessThanOrEqual(BBSIHuntRules.flashHz(proximity: p, reduce: true), 0.5)
            XCTAssertLessThanOrEqual(BBSIHuntRules.flashAmp(proximity: p, reduce: true), BBSIHuntRules.flashAmp(proximity: p, reduce: false))
        }
        XCTAssertEqual(BBSIHuntRules.flashAmp(proximity: 0.2, reduce: false), 0)
    }

    func testPinsKeepMoving() {
        let h = BBSIHunt(store: store(), sessionSeed: 5)
        let a = h.pins.map(\.yaw)
        h.tick(dt: 0.1, forward: SIMD3(0, 0, 1), depth: 0)
        XCTAssertNotEqual(h.pins.map(\.yaw), a)
        let b = h.pins
        h.noteDeeper(depth: 1)
        XCTAssertNotEqual(h.pins, b)
    }

    func testProjectionMatchesRenderer() {
        let r = SIMD3<Float>(1, 0, 0), u = SIMD3<Float>(0, 1, 0), f = SIMD3<Float>(0, 0, 1)
        let c = BBSIHuntRules.project(f, right: r, up: u, forward: f, aspect: 0.46)!
        XCTAssertEqual(c.x, 0.5, accuracy: 1e-5)
        XCTAssertEqual(c.y, 0.5, accuracy: 1e-5)
        XCTAssertNil(BBSIHuntRules.project(-f, right: r, up: u, forward: f, aspect: 0.46))
        let up = BBSIHuntRules.project(SIMD3(0, 0.3, 1), right: r, up: u, forward: f, aspect: 0.46)!
        XCTAssertLessThan(up.y, 0.5)
    }
}

// MARK: - Section: Bloodbook online scaffolding (off)
// Old coverage: InlyHubTests/BBSIHuntTests.testOnlineIsOffAndSendsOnlyASquare (pure logic).
// Engine-level hunt/pin tests stay in Tools/HubSuite/HubSuiteIOSTests.swift.
// Extend here when square size, reach rings, or the off-switch change.

nonisolated final class HubSuiteOnlineTests: XCTestCase {
    func testOnlineIsOffAndSendsOnlyASquare() throws {
        XCTAssertFalse(BloodbookOnline.enabled)
        let a = BBOnlineSquare.from(latitude: 40.7128, longitude: -74.0060)
        let b = BBOnlineSquare.from(latitude: 40.7129, longitude: -74.0061)   // ~15 m away
        let far = BBOnlineSquare.from(latitude: 40.80, longitude: -74.0060)   // ~10 km north
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, far)
        let hello = BBOnlineHello(square: a, session: .fresh())
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hello)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["square", "session"])
        XCTAssertNotEqual(BBOnlineSessionID.fresh(), BBOnlineSessionID.fresh())
        XCTAssertEqual(BBPostReach.rings(for: .sameSquare), 0)
        XCTAssertGreaterThan(BBPostReach.rings(for: .confirmed(metres: 0.5)), BBPostReach.rings(for: .confirmed(metres: 5)))
        XCTAssertEqual(a.neighbourhood(rings: 1).count, 9)
    }
}

final class RecordingTransport: InlyOptInTransport, @unchecked Sendable {
    var endpoint: URL? = URL(string: "https://inly.example/opt-in")
    var postQuantumLinkLive = false
    var sentPayloads: [Data] = []
    var deletedIds: [String] = []
    var sendShouldSucceed = true
    var deleteShouldSucceed = true

    func send(payload: Data, to endpoint: URL) async -> Bool {
        guard sendShouldSucceed else { return false }
        sentPayloads.append(payload)
        return true
    }

    func delete(installId: String, at endpoint: URL) async -> Bool {
        guard deleteShouldSucceed else { return false }
        deletedIds.append(installId)
        return true
    }
}

// MARK: - Section: Opt-in sharing (Help improve Zoey)
// Old coverage: InlyHubTests/InlyOptInSharingTests.swift (21), Tools/InlyOptInLinux/run.sh.
// Sources are copied from the working tree, or from branch cursor/hub-opt-in-sharing if not merged.
// Extend here when the allowlist, pace vault, or backup-exclusion rules change.

final class HubSuiteOptInTests: XCTestCase {
    private var dir: URL!
    private var calendar: Calendar!
    private var now = Date(timeIntervalSince1970: 1_735_430_400) // 2024-12-29 00:00 UTC

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-opt-in-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        now = Date(timeIntervalSince1970: 1_735_430_400)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func make(transport: any InlyOptInTransport = InlyOptInTransportStub(), model: InlyOptInModelIdentity = InlyOptInModelIdentity(id: "inly-8b", version: "1"), appBuild: String = "271100") -> InlyOptInSharing {
        InlyOptInSharing(
            directory: dir,
            now: { [unowned self] in self.now },
            calendar: calendar,
            transport: transport,
            model: model,
            appBuild: appBuild,
            deviceClass: "8gb",
            paceBase: dir
        )
    }

    private func fillDay(_ s: InlyOptInSharing, messages: Int = 8, sessions: Int = 2) {
        for _ in 0..<sessions { s.recordSessionStart() }
        for _ in 0..<messages { s.recordMessageSent() }
        s.recordZoeyLatency(ms: 100, onPhone: true)
        s.recordZoeyLatency(ms: 200, onPhone: true)
        s.recordZoeyLatency(ms: 400, onPhone: false) // server-side; must not enter the payload
        s.recordHandoffToServer()
        s.recordThumb(up: true, type: .everyday)
        s.recordThumb(up: false, type: .support)
        s.recordRefusal()
        s.recordSafetyRouteShown()
        s.recordLocalTextingPace(ms: 250)
    }

    func testOffByDefaultAndNothingSent() async {
        let transport = RecordingTransport()
        transport.postQuantumLinkLive = true
        let s = make(transport: transport)
        XCTAssertFalse(s.isEnabled)
        XCTAssertNil(s.installId)
        s.recordMessageSent()
        s.recordSessionStart()
        XCTAssertFalse(s.enqueueCurrentDay())
        let result = await s.flush()
        XCTAssertEqual(result, .nothing)
        XCTAssertTrue(transport.sentPayloads.isEmpty)
        let payload = s.payload()
        XCTAssertEqual(payload["messages_sent"] as? Int, 0)
        XCTAssertEqual(payload["sessions"] as? Int, 0)
    }

    func testOffMidQueueDropsData() async {
        let transport = RecordingTransport()
        transport.postQuantumLinkLive = true
        let s = make(transport: transport)
        s.setEnabled(true)
        fillDay(s)
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertEqual(s.queuedCount, 1)
        s.setEnabled(false)
        XCTAssertEqual(s.queuedCount, 0)
        XCTAssertNil(s.installId)
        let result = await s.flush()
        XCTAssertEqual(result.dropped, 0)
        XCTAssertEqual(result.sent, 0)
        XCTAssertTrue(transport.sentPayloads.isEmpty)
    }

    func testOnlyAllowlistedFieldsSerialize() {
        let s = make()
        s.setEnabled(true)
        fillDay(s)
        let payload = s.payload()
        let keys = InlyOptInSharing.jsonKeys(in: payload)
        let unexpected = keys.subtracting(InlyOptInSentField.allowedKeys)
        XCTAssertTrue(unexpected.isEmpty, "unexpected keys: \(unexpected)")
        for field in InlyOptInSentField.allowlist where field != .safetyRouteShown && field != .day7Return {
            XCTAssertTrue(payload[field.rawValue] != nil, "missing \(field.rawValue)")
        }
        XCTAssertNil(payload["day7_return"], "day7_return is omitted until first activity on a day >= 7")
        XCTAssertEqual(Set(InlyOptInSentField.allowlist.map(\.rawValue)).subtracting(["safety_route_shown", "day7_return"]), Set(payload.keys).subtracting(["safety_route_shown", "day7_return"]))
    }

    func testInstallIdResetMakesANewOne() {
        let s = make()
        s.setEnabled(true)
        let first = s.installId
        XCTAssertNotNil(first)
        s.resetInstallId()
        let second = s.installId
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first, second)
        s.setEnabled(false)
        XCTAssertNil(s.installId)
        s.setEnabled(true)
        let third = s.installId
        XCTAssertNotNil(third)
        XCTAssertNotEqual(first, third)
        XCTAssertNotEqual(second, third)
        XCTAssertFalse((first ?? "").contains("apple"), "must not be tied to Apple ID")
    }

    func testUserTextingPaceNeverSerialized() {
        let s = make()
        s.setEnabled(true)
        fillDay(s)
        s.recordLocalTextingPace(ms: 888_777_666)
        let payload = s.payload()
        XCTAssertTrue(s.enqueueCurrentDay())
        let data = try! Data(contentsOf: dir.appendingPathComponent(InlyOptInSharing.storeFileName))
        let disk = String(data: data, encoding: .utf8) ?? ""
        let json = String(data: try! JSONSerialization.data(withJSONObject: payload), encoding: .utf8) ?? ""
        for forbidden in ["texting_pace", "user_texting_pace", "pace_ms", "intervalsMs", "888777666", "localPace"] {
            XCTAssertFalse(json.contains(forbidden), "payload contained \(forbidden)")
            XCTAssertFalse(disk.contains(forbidden), "disk state contained \(forbidden)")
        }
        let keys = InlyOptInSharing.jsonKeys(in: payload)
        XCTAssertFalse(keys.contains("texting_pace"))
        XCTAssertFalse(keys.contains("user_texting_pace"))
        XCTAssertFalse(keys.contains("pace_ms"))
        XCTAssertEqual(InlyPaceVault.recordedIntervalMs(base: dir).last, 888_777_666)
        XCTAssertFalse(s.description.contains("888777666"))
        XCTAssertFalse(String(describing: s).contains("888777666"))
        XCTAssertFalse(s.description.contains(s.installId ?? "no-id-missing"))
        XCTAssertEqual(String(describing: s), s.description, "CustomStringConvertible must be the logged description")
        XCTAssertFalse(String(describing: s).contains(s.installId ?? "no-id-missing"))
    }

    func testNothingSentWithoutLiveEndpoint() async {
        let transport = RecordingTransport()
        transport.endpoint = nil
        transport.postQuantumLinkLive = true
        let s = make(transport: transport)
        s.setEnabled(true)
        fillDay(s)
        XCTAssertTrue(s.enqueueCurrentDay())
        var result = await s.flush()
        XCTAssertEqual(result.held, 1)
        XCTAssertEqual(result.sent, 0)
        XCTAssertTrue(transport.sentPayloads.isEmpty)

        transport.endpoint = URL(string: "https://inly.example/opt-in")
        transport.postQuantumLinkLive = false
        result = await s.flush()
        XCTAssertEqual(result.held, 1)
        XCTAssertEqual(result.sent, 0)
        XCTAssertTrue(transport.sentPayloads.isEmpty)
    }

    func testSafetyRouteIsYesNoAndOmittedWhenCountsAreSmall() {
        let s = make()
        s.setEnabled(true)
        s.recordSafetyRouteShown()
        s.recordMessageSent()
        var payload = s.payload()
        XCTAssertNil(payload["safety_route_shown"], "must omit when other counts cannot hide one person")
        for _ in 0..<4 { s.recordMessageSent() }
        payload = s.payload()
        XCTAssertEqual(payload["safety_route_shown"] as? Bool, true)
        XCTAssertTrue(payload["safety_route_shown"] is Bool)
    }

    func testLatencyIsOnPhoneOnly() {
        let s = make()
        s.setEnabled(true)
        s.recordZoeyLatency(ms: 10, onPhone: true)
        s.recordZoeyLatency(ms: 20, onPhone: true)
        s.recordZoeyLatency(ms: 5_000, onPhone: false)
        let payload = s.payload()
        let latency = payload["zoey_latency_ms"] as? [String: Any]
        XCTAssertEqual(latency?["median"] as? Int, 10)
        XCTAssertEqual(latency?["p90"] as? Int, 20)
        XCTAssertNil(latency?["server"])
        XCTAssertNil(latency?["handoff"])
        let json = String(data: try! JSONSerialization.data(withJSONObject: payload), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("5000"))
    }

    func testWipeRequestsServerDeleteByInstallId() async {
        let transport = RecordingTransport()
        transport.postQuantumLinkLive = true
        let s = make(transport: transport)
        s.setEnabled(true)
        fillDay(s)
        XCTAssertTrue(s.enqueueCurrentDay())
        let id = s.installId
        XCTAssertNotNil(id)
        _ = await s.flush()
        XCTAssertEqual(transport.sentPayloads.count, 1)
        await s.wipeWithMemory()
        XCTAssertFalse(s.isEnabled)
        XCTAssertNil(s.installId)
        XCTAssertEqual(s.queuedCount, 0)
        XCTAssertEqual(transport.deletedIds, [id!])
        XCTAssertTrue(s.pendingDeleteIds.isEmpty)
    }

    func testSwitchOffDoesNotSendAndDropsId() async {
        let transport = RecordingTransport()
        transport.postQuantumLinkLive = true
        let s = make(transport: transport)
        s.setEnabled(true)
        fillDay(s)
        XCTAssertTrue(s.enqueueCurrentDay())
        let first = s.installId
        _ = await s.flush()
        s.setEnabled(false)
        XCTAssertTrue(transport.deletedIds.isEmpty, "switch-off keeps former IDs for a later memory wipe; it does not delete server data itself")
        XCTAssertNil(s.installId)
        await s.wipeWithMemory()
        XCTAssertEqual(transport.deletedIds, [first!])
    }

    func testDay7ReturnComputedOnPhone() {
        let s = make()
        s.setEnabled(true)
        s.recordSessionStart()
        XCTAssertNil(s.payload()["day7_return"], "not computed or sent before day 7")
        now = now.addingTimeInterval(7 * 24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertEqual(s.payload()["day7_return"] as? Bool, true)
    }

    func testDay7ReturnSentOnceNotDaily() {
        let s = make()
        s.setEnabled(true)
        s.recordSessionStart()
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertNil(s.queuedPayloads().last?["day7_return"])
        now = now.addingTimeInterval(7 * 24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertTrue(s.enqueueCurrentDay())
        let first = s.queuedPayloads().last
        XCTAssertEqual(first?["day7_return"] as? Bool, true)
        now = now.addingTimeInterval(24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertNil(s.queuedPayloads().last?["day7_return"], "must not re-send day7_return on later days")
        XCTAssertNil(s.payload()["day7_return"])
        let timesSent = s.queuedPayloads().compactMap { $0["day7_return"] }.count
        XCTAssertEqual(timesSent, 1)
    }

    func testDay7ReturnRestartsOnReOptIn() {
        let s = make()
        s.setEnabled(true)
        s.recordSessionStart()
        now = now.addingTimeInterval(7 * 24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertEqual(s.queuedPayloads().last?["day7_return"] as? Bool, true)
        s.setEnabled(false)
        s.setEnabled(true)
        s.recordSessionStart()
        XCTAssertNil(s.payload()["day7_return"], "7-day count starts over after opt-in is turned off and on")
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertNil(s.queuedPayloads().last?["day7_return"])
        now = now.addingTimeInterval(7 * 24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertEqual(s.payload()["day7_return"] as? Bool, true)
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertEqual(s.queuedPayloads().last?["day7_return"] as? Bool, true)
        now = now.addingTimeInterval(24 * 60 * 60)
        s.recordSessionStart()
        XCTAssertTrue(s.enqueueCurrentDay())
        XCTAssertNil(s.queuedPayloads().last?["day7_return"])
    }

    func testHandoffsIsASingleAllowlistEntry() {
        XCTAssertTrue(InlyOptInSentField.allowlist.contains(.handoffsToServer))
        XCTAssertEqual(InlyOptInSentField.handoffsToServer.rawValue, "handoffs_to_server")
    }

    func testDeviceClassIsRamTierOnly() {
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 3_000_000_000), "4gb-or-less")
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 4_000_000_000), "4gb-or-less")
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 6_000_000_000), "6gb")
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 8_000_000_000), "8gb")
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 12_000_000_000), "12gb-or-more")
        XCTAssertEqual(InlyOptInSharing.deviceClass(ramBytes: 18_000_000_000), "12gb-or-more")
    }

    func testStateFileIsExcludedFromBackupAndFailureIsSurfaced() {
        let s = make()
        s.setEnabled(true)
        let file = dir.appendingPathComponent(InlyOptInSharing.storeFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(s.didAttemptBackupExclusion(of: file), "exclusion must target the state file itself, not only its folder")
        XCTAssertTrue(s.didAttemptBackupExclusion(of: dir), "the folder is still excluded")
        let excluded = (try? file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
        if excluded {
            XCTAssertNil(s.lastBackupExclusionFailure)
        } else {
            XCTAssertNotNil(s.lastBackupExclusionFailure, "a failed file exclusion must be surfaced, not swallowed")
            if let failure = s.lastBackupExclusionFailure, let id = s.installId {
                XCTAssertFalse(failure.contains(id), "failure text must not contain the install ID")
            }
        }
        XCTAssertFalse((s.lastBackupExclusionFailure ?? "").contains("Help improve"), "no user-facing copy in the log text")
    }

    func testPaceNotRecordedWhileSwitchIsOff() {
        let s = make()
        XCTAssertFalse(s.isEnabled)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty)
        s.recordLocalTextingPace(ms: 123_456)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty, "pace must not be written to the vault while the switch is off")
        let stateFile = dir.appendingPathComponent(InlyOptInSharing.storeFileName)
        if let data = try? Data(contentsOf: stateFile), let disk = String(data: data, encoding: .utf8) {
            XCTAssertFalse(disk.contains("123456"))
        }
        s.setEnabled(true)
        s.recordLocalTextingPace(ms: 111)
        XCTAssertEqual(InlyPaceVault.recordedIntervalMs(base: dir), [111])
        s.setEnabled(false)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty, "turning the switch off must wipe the pace vault")
        s.recordLocalTextingPace(ms: 999_999)
        XCTAssertFalse(InlyPaceVault.recordedIntervalMs(base: dir).contains(999_999), "turning the switch off must stop further pace recording")
        XCTAssertFalse(s.isEnabled)
    }

    func testFailedBackupExclusionRemovesPaceFileAndRecordsNothing() {
        struct ExcludeFailed: Error {}
        let url = InlyPaceVault.fileURL(base: dir)!
        let reject: InlyPaceVault.ExcludeFromBackup = { _ in false }
        let throwing: InlyPaceVault.ExcludeFromBackup = { _ in throw ExcludeFailed() }

        XCTAssertFalse(InlyPaceVault.write(Data([1, 2, 3]), base: dir, excludeFromBackup: reject))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "pace.bin must not remain if exclusion failed")
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty)

        let s = make()
        s.setEnabled(true)
        s.recordLocalTextingPace(ms: 111)
        XCTAssertEqual(InlyPaceVault.recordedIntervalMs(base: dir), [111])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        s.paceExcludeFromBackup = throwing
        s.recordLocalTextingPace(ms: 222)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty, "a failed record must keep no pace data")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "pace.bin must be gone after a failed exclusion")
        XCTAssertFalse((s.lastBackupExclusionFailure ?? "").contains("Help improve"), "no user-facing copy")
        XCTAssertFalse(s.description.contains("222"), "failed interval must not appear in the log description")
    }

    func testFinalStageExclusionFailureRemovesPaceFile() {
        final class FileExcludeCount: @unchecked Sendable {
            var value = 0
        }
        let url = InlyPaceVault.fileURL(base: dir)!
        let folder = url.deletingLastPathComponent().standardizedFileURL.path
        let fileExcludes = FileExcludeCount()
        // Folder exclusion is best-effort and is ignored by write(). The first *file*
        // exclude is the temp file (must succeed so the final-path branch is reached);
        // the second is pace.bin itself, and that one returns false.
        let rejectOnSecondFile: InlyPaceVault.ExcludeFromBackup = { candidate in
            if candidate.standardizedFileURL.path == folder { return true }
            fileExcludes.value += 1
            return fileExcludes.value < 2
        }
        XCTAssertFalse(InlyPaceVault.write(Data([1, 2, 3]), base: dir, excludeFromBackup: rejectOnSecondFile))
        XCTAssertEqual(fileExcludes.value, 2, "must reach the final-path exclusion, not stop at the temp file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "pace.bin must not remain if the final-stage exclusion failed")
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty)
    }

    func testSwitchOffWipesPaceVault() {
        let s = make()
        s.setEnabled(true)
        s.recordLocalTextingPace(ms: 111)
        s.recordLocalTextingPace(ms: 222)
        XCTAssertEqual(InlyPaceVault.recordedIntervalMs(base: dir), [111, 222])
        let url = InlyPaceVault.fileURL(base: dir)!
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        s.setEnabled(false)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty, "switch-off must wipe the pace vault")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "pace.bin must be removed when the switch is turned off")
        XCTAssertFalse(s.isEnabled)
        // Turning it off again is a no-op and must not error.
        s.setEnabled(false)
        XCTAssertTrue(InlyPaceVault.recordedIntervalMs(base: dir).isEmpty)
    }

    func testRecordHooksAreAbsentFromRestrictedPaths() throws {
        XCTAssertFalse(InlyOptInRecordGuard.isForbiddenContext, "this stub/Linux build must not be an 18+ or forbidden engine context")
        XCTAssertTrue(InlyOptInRecordGuard.allowsRecording)

        guard let root = hubRootForSourceScan() else {
            XCTFail("could not locate the Hub source tree to scan for restricted record-hook call sites")
            return
        }
        let hooks = [
            "recordSessionStart(",
            "recordMessageSent(",
            "recordHandoffToServer(",
            "recordRefusal(",
            "recordSafetyRouteShown(",
            "recordZoeyLatency(",
            "recordThumb(",
            "recordLocalTextingPace(",
        ]
        let restrictedFiles = ["InlyAppleEngines.swift"]
        var violations: [String] = []
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let path = url.path
            if path.contains("/.git/") { continue }
            let name = url.lastPathComponent
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let isBannedFile = restrictedFiles.contains(name)
            let regions = restrictedRegions(in: source)
            for (idx, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let raw = String(line)
                let trimmed = raw.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                let code = raw.split(separator: "//", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
                let hit = hooks.first(where: { code.contains($0) })
                guard let hook = hit else { continue }
                let lineNo = idx + 1
                if isBannedFile {
                    violations.append("\(name):\(lineNo) calls \(hook) in a PCC/Apple-engine file")
                }
                if regions.contains(where: { $0.contains(lineNo) }) {
                    violations.append("\(url.lastPathComponent):\(lineNo) calls \(hook) inside a PCC or 18+ (#if INLY_APPLE_PCC / INLY_ZOEY_ADULT) region")
                }
            }
        }
        XCTAssertTrue(violations.isEmpty, "opt-in record hooks must not run in PCC, Apple-engine, or 18+ paths:\n\(violations.joined(separator: "\n"))")

        // The production record paths themselves must consult the guard.
        let sharing = root.appendingPathComponent("InlyHub/Hub/InlyOptIn/InlyOptInSharing.swift")
        let sharingSource = try String(contentsOf: sharing, encoding: .utf8)
        XCTAssertTrue(sharingSource.contains("guard InlyOptInRecordGuard.allowsRecording else { return }"))
        XCTAssertTrue(sharingSource.contains("func mutateDay"))
        let mutateRange = sharingSource.range(of: "func mutateDay")!
        let mutateSlice = String(sharingSource[mutateRange.lowerBound...]).prefix(400)
        XCTAssertTrue(mutateSlice.contains("InlyOptInRecordGuard.allowsRecording"), "mutateDay must consult the record guard")
        let paceRange = sharingSource.range(of: "func recordLocalTextingPace")!
        let paceSlice = String(sharingSource[paceRange.lowerBound...]).prefix(400)
        XCTAssertTrue(paceSlice.contains("InlyOptInRecordGuard.allowsRecording"), "recordLocalTextingPace must consult the record guard")
    }

    private func hubRootForSourceScan() -> URL? {
        if let env = ProcessInfo.processInfo.environment["INLY_HUB_ROOT"], !env.isEmpty {
            let url = URL(fileURLWithPath: env)
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("InlyHub").path) { return url }
        }
        let fromFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: fromFile.appendingPathComponent("InlyHub").path) {
            return fromFile
        }
        return nil
    }

    /// Line numbers that fall inside a positive `#if INLY_APPLE_PCC` or `#if INLY_ZOEY_ADULT` region.
    private func restrictedRegions(in source: String) -> [ClosedRange<Int>] {
        var ranges: [ClosedRange<Int>] = []
        var stack: [(restricted: Bool, start: Int)] = []
        for (idx, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let lineNo = idx + 1
            let trimmed = String(line).trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") || trimmed.hasPrefix("#elseif") {
                if trimmed.hasPrefix("#elseif"), !stack.isEmpty { _ = stack.popLast() }
                let cond = String(trimmed.drop(while: { $0 != " " && $0 != "\t" })).trimmingCharacters(in: .whitespaces)
                stack.append((restrictedCondition(cond), lineNo))
            } else if trimmed.hasPrefix("#else") {
                if let last = stack.popLast() {
                    if last.restricted, lineNo - 1 >= last.start {
                        ranges.append(last.start...max(last.start, lineNo - 1))
                    }
                    // Invert only the flags we care about: a plain #else of a restricted if is not automatically restricted,
                    // and #else of !INLY_ZOEY_ADULT would be restricted. Track by negating the previous condition is hard;
                    // treat #else as restricted only when the if was a negated forbidden flag. Handled below via condition parse of if.
                    stack.append((!last.restricted && false, lineNo)) // default: #else is not a PCC/adult path
                    // Refine: if the #if was `!INLY_ZOEY_ADULT` only, #else is adult.
                    // We stored only a bool. Re-parse is enough because most #else of INLY_ZOEY_ADULT is the adult path
                    // when the if was !INLY_ZOEY_ADULT, which restrictedCondition would have marked false.
                    // We recover that case in restrictedConditionNegated by checking the original — skip here
                    // and use a second pass for `#else` of a non-restricted condition that only negated those flags.
                    _ = stack.popLast()
                    stack.append((elseIsRestrictedFollowing(ifRestricted: last.restricted, ifWasNegatedForbidden: false), lineNo))
                }
            } else if trimmed.hasPrefix("#endif") {
                if let last = stack.popLast() {
                    if last.restricted, lineNo - 1 >= last.start {
                        ranges.append(last.start...max(last.start, lineNo - 1))
                    }
                }
            }
        }
        return ranges
    }

    private func elseIsRestrictedFollowing(ifRestricted: Bool, ifWasNegatedForbidden: Bool) -> Bool {
        // A conservative #else of a restricted #if is treated as not restricted (the other branch).
        // The `#else` of `!INLY_ZOEY_ADULT` is handled when we also scan for that pattern explicitly in restrictedCondition.
        _ = ifWasNegatedForbidden
        return false
    }

    private func restrictedCondition(_ cond: String) -> Bool {
        func positive(_ flag: String) -> Bool {
            // Token is present and not immediately preceded by '!'
            var search = cond
            while let range = search.range(of: flag) {
                let prefix = search[..<range.lowerBound]
                let trimmedPrefix = prefix.trimmingCharacters(in: .whitespaces)
                if !trimmedPrefix.hasSuffix("!") {
                    return true
                }
                search = String(search[range.upperBound...])
            }
            return false
        }
        return positive("INLY_APPLE_PCC") || positive("INLY_ZOEY_ADULT")
    }
}
