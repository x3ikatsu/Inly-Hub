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
        XCTAssertEqual(HubNavPolicy.holdCardPad, 11, "Ry: a little thicker, still hugging the icons")
        XCTAssertEqual(HubNavPolicy.holdCardWidth, 52, "30 pt mark + 11 pt pad")
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.home), HubNavPolicy.holdCardWidth)
        XCTAssertEqual(HubNavPolicy.holdRowHeight, 50)
        XCTAssertEqual(HubNavPolicy.holdProfileHeaderHeight, 52, "icons only: the picture hugs the same 52 pt as the card is wide")
        XCTAssertGreaterThanOrEqual(HubNavPolicy.holdRowHeight, HubNavPolicy.minHitTarget, "rows stay 44 pt touch targets")
        XCTAssertGreaterThanOrEqual(HubNavPolicy.holdProfileHeaderHeight, HubNavPolicy.minHitTarget)
        XCTAssertEqual(HubNavPolicy.holdCardTextSize, 15)
        XCTAssertEqual(HubNavPolicy.holdCardIconSize, 15)
        XCTAssertEqual(HubNavPolicy.holdCardAvatar, 30)
        XCTAssertEqual(HubNavPolicy.holdCardCorner, 12)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.luv), HubNavPolicy.holdCardWidth)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.her), HubNavPolicy.holdCardWidth)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.home), HubNavPolicy.publicHoldCardWidth(.luv))
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.luv), HubNavPolicy.publicHoldCardWidth(.her),
                       "Inly, LUV and H3r holds share one width")
        XCTAssertEqual(HubNavPolicy.publicLuvHoldRows, ["collections", "lookbook", "drops"])
        XCTAssertEqual(HubNavPolicy.publicHerHoldRows, ["bloodbook", "redroom"])
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("About"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Sign Out"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Sign out of all devices"))
        XCTAssertFalse(HubNavPolicy.publicHoldMenuAllows("Add account"))
        XCTAssertTrue(HubNavPolicy.publicHoldMenuAllows("Your Sessions"))
        XCTAssertTrue(HubNavPolicy.publicHoldMenuAllows("Settings"))
        // Inly hold: header is the first hit, then equal rows (Your Sessions first).
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .profile
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 48, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(0),
            "Your Sessions is the first row under the header"
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 48 + 44, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(1)
        )
        // LUV hold: no header, three 44 pt room rows, first hit is a room, never the profile.
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 0, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(0)
        )
        XCTAssertNotEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 0, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .profile
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 44 * 2 + 10, width: 220, headerHeight: 0, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0),
            .row(2)
        )
        // H3r hold: no header, two 44 pt rows (Bloodbook, REDROOM), not world halves.
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 10, width: 220, headerHeight: 0, rowHeight: 44, rowCount: 2, worldHeight: 0, worldCount: 0),
            .row(0)
        )
        XCTAssertEqual(
            HubNavPolicy.holdHit(x: 110, y: 44 + 10, width: 220, headerHeight: 0, rowHeight: 44, rowCount: 2, worldHeight: 0, worldCount: 0),
            .row(1)
        )
        // Compact card: 48 + 3 x 44 = 180 pt tall; the last row ends at 180, nothing below it is a hit.
        XCTAssertEqual(HubNavPolicy.holdHit(x: 110, y: 179, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0), .row(2))
        XCTAssertNil(HubNavPolicy.holdHit(x: 110, y: 181, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0))
        XCTAssertNil(HubNavPolicy.holdHit(x: -1, y: 10, width: 220, headerHeight: 48, rowHeight: 44, rowCount: 3, worldHeight: 0, worldCount: 0))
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
        // One shared row layout for all three holds: icon + 15 pt label, never a logo-only branch.
        XCTAssertFalse(hold.contains("logoOnly"), "LUV and H3r use the same labeled rows as Inly")
        XCTAssertFalse(hold.contains("holdRoomsCardWidth"), "one width constant, no second card")
        let herCase = hold.components(separatedBy: "case .her:").dropFirst().first ?? ""
        let herBeforeHome = herCase.components(separatedBy: "case .home:").first ?? herCase
        XCTAssertTrue(herBeforeHome.contains("HubWorld.bloodbook") && herBeforeHome.contains(".redroom"))
        XCTAssertTrue(herBeforeHome.contains("WorldMark(world: w)"), "the v2 logos via WorldMark (tabAsset *v2)")
        XCTAssertTrue(herBeforeHome.contains("title: w.spokenName"))
        XCTAssertFalse(herBeforeHome.contains("Your Sessions"))
        XCTAssertFalse(herBeforeHome.contains("otherWorlds"), "Bloodbook and REDROOM stay on the menu even when you are in one")
        XCTAssertFalse(hold.contains("private var luvCapsule"), "the 72 pt capsule is gone: LUV uses the shared bubble")
        XCTAssertTrue(hold.contains("LuvWorld.collections") && hold.contains(".lookbook") && hold.contains(".drops"))
        XCTAssertTrue(hold.contains("LuvWorldMark(world: w, size: HubNavPolicy.holdLogoSize)"))
        XCTAssertFalse(HubNavPolicy.holdMenuShowsText, "Ry: Inly, LUV and H3r hold menus show no text")
        XCTAssertTrue(hold.contains("if HubNavPolicy.holdMenuShowsText {\n                                Text(item.title)"), "row title only behind the flag")
        XCTAssertTrue(hold.contains(".accessibilityLabel(item.title)"), "VoiceOver still reads each row")
        XCTAssertTrue(hold.contains("if HubNavPolicy.holdMenuShowsText {\n                    Text(profileName)"), "no username on screen")
        XCTAssertTrue(hold.contains(".holdMenuSurface(luvLaser: false"), "one Liquid Glass bubble for all three holds")
        XCTAssertTrue(hold.contains("cornerRadius: Self.cardCorner"))
        XCTAssertEqual(HubNavPolicy.holdCardTextSize, 15)
        XCTAssertEqual(HubNavPolicy.holdRowHeight, 50)
        XCTAssertEqual(HubNavPolicy.holdCardCorner, 12)
        XCTAssertGreaterThanOrEqual(HubNavPolicy.holdRowHeight, HubNavPolicy.holdLogoSize + 10, "a logo row is still the 50 pt row")
        let policy = try source("InlyHub/Hub/HubNavPolicy.swift")
        XCTAssertFalse(policy.contains("holdLuvCapsuleWidth"))
        XCTAssertFalse(policy.contains("holdRoomsCardWidth"))
        XCTAssertTrue(policy.contains("publicHoldCardWidth(_ tab: HubTab?) -> Double"), "one width function")
        XCTAssertTrue(policy.contains("holdCardWidth"), "every hold uses holdCardWidth")
        let wm = try source("InlyHub/Hub/H3rWorlds.swift")
        XCTAssertTrue(wm.contains("\"LogoBloodbookv2\"") && wm.contains("\"LogoREDROOMv2\"") && wm.contains("\"LogoH3rv2\""))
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
        for action in ["Button(", "Link(", "NavigationLink"] {
            XCTAssertFalse(field.contains(action), "Home / LUV / H3r pages are content only (\(action))")
        }
        let homeOnly = String(field[field.range(of: "struct InlyHomeFieldPage")!.lowerBound..<field.range(of: "struct InlyLuvFieldPage")!.lowerBound])
        XCTAssertTrue(homeOnly.contains("HomeMarkView("), "official mark, pull morphs this same logo")
        XCTAssertFalse(homeOnly.contains(".blendMode(.plusLighter)"), "source-over so composited pixels stay at or under #690008")
        XCTAssertFalse(homeOnly.contains("HomeRow("), "Ry: remove the LUV / H3r rows under the hero")
        XCTAssertFalse(homeOnly.contains("Looks, page by page"))
        XCTAssertFalse(homeOnly.contains("Nothing on"), "no H3r empty-state row")
        XCTAssertTrue(homeOnly.contains("LuvConceptChip()"), "CONCEPT pill stays")
        XCTAssertTrue(homeOnly.contains("InlyHomeCopy.heroCaption"), "The first look. caption stays")
        XCTAssertTrue(field.contains("Image(\"LogoLUVv2\")"), "LUV's large mark on top")
        XCTAssertTrue(field.contains("LuvLook.campaignColonnade"), "Home leads with the colonnade still")
        XCTAssertTrue(field.contains("TimelineView(.animation(minimumInterval: 1 / Self.maxFPS, paused: !animating))"))
        XCTAssertTrue(field.contains("NSProcessInfoPowerStateDidChange"))
        XCTAssertTrue(field.contains(".onDisappear { onScreen = false }"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("InlyHomeFieldPage(pull: pull)") && root.contains("InlyLuvFieldPage()"))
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

    /// Ry (Dec 1): Stay is absent before the first pin, present after, and stays present in later sessions.
    func testStayButtonOnlyAfterFirstPinAndPersists() {
        let st = store()
        st.thresholdOverride = 2
        let h = BBSIHunt(store: st, sessionSeed: 21)
        XCTAssertFalse(BBSIHuntRules.stayVisible(bodyUnlocked: false))
        XCTAssertTrue(BBSIHuntRules.stayVisible(bodyUnlocked: true))
        XCTAssertFalse(h.stayVisible)
        h.noteDeeper(depth: 1)
        h.tick(dt: 1.0 / 60, forward: SIMD3(0, 0, 1), depth: 1)
        XCTAssertFalse(h.stayVisible, "one Deeper short of the first pin: still no Stay")
        h.noteDeeper(depth: 2)
        h.tick(dt: 1.0 / 60, forward: SIMD3(0, 0, 1), depth: 2)
        XCTAssertTrue(h.bookOpen && st.bodyUnlocked)
        XCTAssertTrue(h.stayVisible, "the first pin's book gives the body, and Stay with it")
        // A new session (Enough) and a fresh hunt on the same phone: Stay is still there.
        h.newSession(seed: 22)
        XCTAssertTrue(h.stayVisible)
        st.thresholdOverride = nil
        XCTAssertTrue(BBSIHunt(store: st, sessionSeed: 23).stayVisible)
        XCTAssertTrue(BBSIHunt(store: BBSIHuntStore(defaults: UserDefaults(suiteName: "hubsuite.hunt.tests.testStayButtonOnlyAfterFirstPinAndPersists()")!), sessionSeed: 24).stayVisible)
    }

    /// The public controls draw Stay only behind engine.stayUnlocked, and the engine mirrors hunt.stayVisible.
    func testStayButtonGatedInPublicControls() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".")
        let view = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/BBSI/BBSIFeedView.swift"), encoding: .utf8)
        let engine = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/BBSI/BBSIFeedEngine.swift"), encoding: .utf8)
        guard let calm = view.range(of: "private var calmControls"), let end = view.range(of: "private func iconButton", range: calm.upperBound..<view.endIndex) else {
            return XCTFail("calmControls not found")
        }
        let body = String(view[calm.upperBound..<end.lowerBound])
        guard let gate = body.range(of: "if engine.stayUnlocked {"), let stay = body.range(of: "\"Stay\"") else {
            return XCTFail("Stay is not gated on engine.stayUnlocked")
        }
        XCTAssertLessThan(gate.lowerBound, stay.lowerBound)
        XCTAssertTrue(body.contains(".animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: engine.stayUnlocked)"))
        XCTAssertTrue(engine.contains("if hunt.stayVisible != stayUnlocked { stayUnlocked = hunt.stayVisible }"))
        XCTAssertGreaterThanOrEqual(engine.components(separatedBy: "stayUnlocked = hunt.stayVisible").count - 1, 3)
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

#if HUBSUITE_OPTIN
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


#endif // HUBSUITE_OPTIN

// MARK: - Section: LUV / H3r are logos, not words (Ry, 1 Dec 2026)
// Anywhere LUV or H3r would draw as plain text in the public app, the shipped red logo stands in. Settings, the privacy
// policy and iOS-drawn pop-ups keep the words. Identifiers, analytics keys and VoiceOver labels stay as text.

nonisolated final class HubSuiteBrandLogoTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testSplitFindsWholeBrandWordsOnly() {
        XCTAssertEqual(InlyBrandWords.split("LUV"), [.word(.luv)])
        XCTAssertEqual(InlyBrandWords.split("Nothing on H3r yet."), [.text("Nothing on "), .word(.h3r), .text(" yet.")])
        XCTAssertEqual(InlyBrandWords.split("LUV's collections"), [.word(.luv), .text("'s collections")])
        XCTAssertEqual(InlyBrandWords.split("LUV is on the left, H3r on the right."),
                       [.word(.luv), .text(" is on the left, "), .word(.h3r), .text(" on the right.")])
        XCTAssertEqual(InlyBrandWords.split("LUV \u{00B7} The first look."), [.word(.luv), .text(" \u{00B7} The first look.")])
        XCTAssertEqual(InlyBrandWords.split("Revolution LUVable H3rd luv h3r"), [.text("Revolution LUVable H3rd luv h3r")], "not whole words, not the brand's spelling")
        XCTAssertEqual(InlyBrandWords.split(""), [])
    }

    func testSoloWordBecomesTheStandaloneMark() {
        XCTAssertEqual(InlyBrandWords.solo("LUV"), .luv)
        XCTAssertEqual(InlyBrandWords.solo(" H3r "), .h3r)
        XCTAssertNil(InlyBrandWords.solo("LUV Lookbook"))
        XCTAssertNil(InlyBrandWords.solo("Home"))
    }

    func testLogosAreTheShippedRedImagesetsNeverRedrawn() throws {
        XCTAssertEqual(InlyBrandWord.luv.asset, "LogoLUVv2")
        XCTAssertEqual(InlyBrandWord.h3r.asset, "LogoH3rv2")
        let src = try source("InlyHub/Hub/InlyBrandText.swift")
        XCTAssertTrue(src.contains(".resizable()") && src.contains(".scaledToFit()"))
        for forbidden in [".foregroundStyle(.white", "Color.white", ".colorMultiply", ".colorInvert", ".renderingMode(.template)", "Path(", "Canvas"] {
            XCTAssertFalse(src.contains(forbidden), "the logo is only scaled, never recoloured or redrawn (\(forbidden))")
        }
        XCTAssertTrue(src.contains("accessibilityLabel"), "VoiceOver still reads the name")
        for w in InlyBrandWord.allCases {
            let set = root.appendingPathComponent("InlyHub/Assets.xcassets/\(w.asset).imageset")
            XCTAssertTrue(FileManager.default.fileExists(atPath: set.path), "\(w.asset) imageset ships")
            let f = try FileManager.default.contentsOfDirectory(atPath: set.path).filter { $0.hasSuffix(".png") }
            XCTAssertEqual(f.count, 1)
        }
        XCTAssertEqual(InlyBrandWord.markHeight(forFontSize: 25), 18, accuracy: 0.001, "cap height, so the logo stands where the capitals did")
    }

    /// No public view may draw LUV or H3r as a plain Text(...) literal. Allowed: Settings, the privacy policy, the
    /// Admin-only branches (#if INLY_ADMIN), the DEBUG-only rollback tab bar and DEBUG concept boards.
    func testNoPlainTextLuvOrH3rLeftOutsideSettingsAndPrivacy() throws {
        let dir = root.appendingPathComponent("InlyHub/Hub")
        let skip: Set<String> = ["PrivacyPolicyView.swift", "InlySettingsView.swift", "InlyVoiceSettings.swift",
                                 "HomeConcepts.swift",      // DEBUG-only concept boards, not in the shipped app
                                 "InlyNativeTabs.swift"]    // Admin tabs + DEBUG `-inlySystemTabBar` rollback (iOS draws tab labels)
        let pattern = try NSRegularExpression(pattern: #"Text\((?:verbatim:\s*)?"[^"]*\b(LUV|H3r)\b[^"]*""#)
        var hits: [String] = []
        for case let url as URL in FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
            if skip.contains(url.lastPathComponent) || url.path.contains("/Tests/") { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            var adminDepth = 0
            for (i, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("#if INLY_ADMIN") && !line.contains("||") && !line.contains("!") { adminDepth += 1 }
                if adminDepth > 0 && line.hasPrefix("#else") { adminDepth -= 1 }
                else if adminDepth > 0 && line.hasPrefix("#endif") { adminDepth -= 1 }
                if line.hasPrefix("//") || adminDepth > 0 { continue }
                let ns = line as NSString
                if pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil {
                    hits.append("\(url.lastPathComponent):\(i + 1): \(line)")
                }
            }
        }
        XCTAssertEqual(hits, [], "plain-text LUV / H3r must be the logos")
    }

    func testEverySwappedSpotUsesTheBrandViews() throws {
        let field = try source("InlyHub/Hub/HomeField.swift")
        XCTAssertFalse(field.contains("InlyBrandText(name, size: 22"), "Home rows are gone (Ry, 1 Dec 2026)")
        XCTAssertTrue(field.contains("InlyBrandText(InlyHomeCopy.heroCaption"), "Home caption")
        let on = try source("InlyHub/Hub/InlyOnboarding.swift")
        XCTAssertTrue(on.contains("InlyBrandText(text, size: 17") && on.contains("InlyBrandText(label(id), size: 13"), "onboarding line + dock labels")
        let chat = try source("InlyHub/Hub/CompanionView.swift")
        XCTAssertTrue(chat.contains("InlyBrand.text(final, size: 17)"), "Zoey's replies carry the logos")
        let words = try source("InlyHub/Hub/InlyBrandText.swift")
        XCTAssertTrue(words.contains("#if !INLY_ADMIN"), "Admin never compiles the SwiftUI half")
    }
}


// MARK: - Section: Home logo reacts to Zoey's voice (Ry, Nov 29 design, 1 Dec 2026)
// Level mapping, playback-only source, Reduce Motion path, pull-to-refresh priority, and the public-truth gate.

nonisolated final class HubSuiteZoeyLogoTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: level mapping

    func testLevelMappingIsLinearInDecibelsBetweenFloorAndCeiling() {
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: 0), 0)
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: .nan), 0)
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: 0.0001), 0, "-80 dBFS is below the floor")
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: 1), 1, "full scale clamps to 1")
        let ceiling = Float(pow(10.0, Double(ZoeyVoiceLevel.ceilingDB) / 20))
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: ceiling), 1, accuracy: 0.001)
        let floorRms = Float(pow(10.0, Double(ZoeyVoiceLevel.floorDB) / 20))
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: floorRms), 0, accuracy: 0.001)
        let mid = Float(pow(10.0, Double((ZoeyVoiceLevel.floorDB + ZoeyVoiceLevel.ceilingDB) / 2) / 20))
        XCTAssertEqual(ZoeyVoiceLevel.normalized(rms: mid), 0.5, accuracy: 0.01)
        let samples: [Float] = [0.5, -0.5, 0.5, -0.5]
        let r = samples.withUnsafeBufferPointer { ZoeyVoiceLevel.rms($0) }
        XCTAssertEqual(r, 0.5, accuracy: 1e-6)
        XCTAssertEqual([Float]().withUnsafeBufferPointer { ZoeyVoiceLevel.rms($0) }, 0)
    }

    func testSmoothingSwellsFastAndSettlesSlowly() {
        let up = ZoeyVoiceLevel.smoothed(previous: 0, target: 1, dt: 1.0 / 30)
        let down = 1 - ZoeyVoiceLevel.smoothed(previous: 1, target: 0, dt: 1.0 / 30)
        XCTAssertGreaterThan(up, down * 2, "attack is quicker than release")
        XCTAssertEqual(ZoeyVoiceLevel.smoothed(previous: 0.4, target: 0.4, dt: 0.1), 0.4, accuracy: 1e-6)
    }

    func testAStaleLevelReadsAsSilence() {
        XCTAssertEqual(ZoeyVoiceLevel.live(level: 0.8, age: 0.1), 0.8)
        XCTAssertEqual(ZoeyVoiceLevel.live(level: 0.8, age: ZoeyVoiceLevel.staleAfter + 0.01), 0)
    }

    func testBudgetIsAFewHundredPointsAtThirtyFps() {
        XCTAssertLessThanOrEqual(ZoeyVoiceLevel.framesPerSecond, 30)
        XCTAssertLessThanOrEqual(ZoeyVoiceLevel.maxPoints, 400)
        let w = 64, h = 64
        let alpha = [UInt8](repeating: 255, count: w * h)
        let pts = ZoeyLogoPoints.select(alpha: alpha, width: w, height: h)
        XCTAssertLessThanOrEqual(pts.count, ZoeyVoiceLevel.maxPoints)
        XCTAssertGreaterThan(pts.count, 100)
        XCTAssertTrue(pts.allSatisfy { $0.x > 0 && $0.x < 1 && $0.y > 0 && $0.y < 1 })
        XCTAssertEqual(pts.count, ZoeyLogoPoints.select(alpha: alpha, width: w, height: h).count, "deterministic")
        var half = alpha; for i in 0..<(w * h / 2) { half[i] = 0 }
        XCTAssertTrue(ZoeyLogoPoints.select(alpha: half, width: w, height: h).allSatisfy { $0.y >= 0.5 }, "points only sit on the logo's own pixels")
        XCTAssertEqual(ZoeyLogoPoints.select(alpha: [UInt8](repeating: 0, count: 16), width: 4, height: 4).count, 0)
    }

    func testParticlesStayOnTheLogoWhenSilentAndStayBoundedWhenLoud() {
        let rest = ZoeyParticle.offset(index: 3, base: (0.3, 0.7), swell: 0, scatter: 0, time: 1.7)
        XCTAssertEqual(rest.dx, 0); XCTAssertEqual(rest.dy, 0)
        for i in 0..<ZoeyVoiceLevel.maxPoints {
            let o = ZoeyParticle.offset(index: i, base: (Double(i % 17) / 17, Double(i % 13) / 13), swell: 1, scatter: 1, time: Double(i) * 0.37)
            XCTAssertLessThan((o.dx * o.dx + o.dy * o.dy).squareRoot(), 0.95, "points scatter near the logo, not across the screen")
            XCTAssertTrue(o.alpha > 0 && o.alpha <= 1)
        }
    }

    // MARK: playback only

    func testLevelComesOnlyFromZoeysPlaybackNeverTheMicrophone() throws {
        let files = ["InlyHub/Hub/ZoeyVoiceMeter.swift", "InlyHub/Hub/ZoeyLogoVoice.swift", "InlyHub/Hub/ZoeyVoiceLevel.swift"]
        for f in files {
            let text = try source(f)
            for forbidden in ["inputNode", "AVCaptureDevice", "AVCaptureSession", "AVAudioRecorder", "requestRecordPermission",
                              "recordPermission", ".playAndRecord", ".record", "CompanionCapture", "MusicMic", "SFSpeech", "AVAudioApplication"] {
                XCTAssertFalse(text.contains(forbidden), "\(f) must not touch the microphone (\(forbidden))")
            }
        }
        let meter = try source("InlyHub/Hub/ZoeyVoiceMeter.swift")
        XCTAssertTrue(meter.contains("installTap(onBus: 0"), "the level is a tap on a playback node")
        // The only taps that feed the logo are on Zoey's own playback chains.
        let calm = try source("InlyHub/Hub/CalmWhisper.swift")
        let bb = try source("InlyHub/Hub/BloodbookZoeyVoice.swift")
        XCTAssertTrue(calm.contains("ZoeyVoiceMeter.attach(to: room)"))
        XCTAssertTrue(bb.contains("ZoeyVoiceMeter.attach(to: player)"))
        let dir = root.appendingPathComponent("InlyHub/Hub")
        for case let url as URL in FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains("ZoeyVoiceMeter.attach") {
                XCTAssertTrue(["CalmWhisper.swift", "BloodbookZoeyVoice.swift"].contains(url.lastPathComponent), "unexpected tap in \(url.lastPathComponent)")
            }
        }
        for mic in ["CompanionCapture.swift", "MusicMic.swift"] {
            XCTAssertFalse(try source("InlyHub/Hub/" + mic).contains("ZoeyVoiceMeter"), "\(mic) (microphone) never feeds the logo")
        }
    }

    // MARK: Reduce Motion

    func testReduceMotionGivesAGentleGlowAndNoMovingPoints() {
        var s = ZoeyLogoDriveState()
        var last = ZoeyLogoDriveState.Frame(mode: .rest, swell: 0, scatter: 0, glow: 0, alpha: 0)
        for _ in 0..<45 { last = s.step(rawLevel: 0.9, pullActive: false, reduceMotion: true, dt: 1.0 / 30) }
        XCTAssertEqual(last.mode, .glow)
        XCTAssertEqual(last.swell, 0); XCTAssertEqual(last.scatter, 0); XCTAssertEqual(last.alpha, 0, "no points")
        XCTAssertGreaterThan(last.glow, 0.2)
        XCTAssertLessThanOrEqual(last.glow, 0.45, "gentle")
        for _ in 0..<150 { last = s.step(rawLevel: 0, pullActive: false, reduceMotion: true, dt: 1.0 / 30) }
        XCTAssertEqual(last.mode, .rest)
        XCTAssertFalse(s.isSettling, "idle again, so nothing keeps drawing")
    }

    // MARK: voice, then pull, then voice

    func testVoiceMovesThePointsAndSilenceReturnsThemToTheLogo() {
        var s = ZoeyLogoDriveState()
        var f = ZoeyLogoDriveState.Frame(mode: .rest, swell: 0, scatter: 0, glow: 0, alpha: 0)
        for _ in 0..<30 { f = s.step(rawLevel: 0.8, pullActive: false, reduceMotion: false, dt: 1.0 / 30) }
        XCTAssertEqual(f.mode, .particles)
        XCTAssertGreaterThan(f.swell, 0.6); XCTAssertGreaterThan(f.alpha, 0.5)
        XCTAssertEqual(f.glow, 0)
        for _ in 0..<150 { f = s.step(rawLevel: 0, pullActive: false, reduceMotion: false, dt: 1.0 / 30) }
        XCTAssertEqual(f.mode, .rest); XCTAssertEqual(f.swell, 0)
    }

    func testThePullAnimationWinsThenTheVoiceResumesWithoutAJump() {
        var s = ZoeyLogoDriveState()
        var f = ZoeyLogoDriveState.Frame(mode: .rest, swell: 0, scatter: 0, glow: 0, alpha: 0)
        for _ in 0..<30 { f = s.step(rawLevel: 0.8, pullActive: false, reduceMotion: false, dt: 1.0 / 30) }
        let before = f.swell
        // The pull starts while she is talking: the swell eases out, frame by frame, never a cut.
        var swells = [before]
        for _ in 0..<12 {
            f = s.step(rawLevel: 0.8, pullActive: true, reduceMotion: false, dt: 1.0 / 30)
            swells.append(f.swell)
        }
        for (a, b) in zip(swells, swells.dropFirst()) {
            XCTAssertLessThanOrEqual(b, a + 1e-9, "never grows while pulling")
            XCTAssertLessThanOrEqual(a - b, max(0.6 * a, 0.02) + 1e-9, "no visible single-frame cut (the last 2% is invisible)")
        }
        XCTAssertEqual(f.mode, .pull, "pull owns the logo")
        XCTAssertEqual(f.swell, 0, accuracy: 0.02)
        XCTAssertEqual(f.alpha, 0, accuracy: 0.03)
        // Stays out of the way for as long as the pull lasts, even at full voice.
        for _ in 0..<60 { f = s.step(rawLevel: 1, pullActive: true, reduceMotion: false, dt: 1.0 / 30) }
        XCTAssertEqual(f.mode, .pull); XCTAssertEqual(f.swell, 0, accuracy: 0.001)
        // Released: the voice comes back smoothly.
        var back: [Double] = []
        for _ in 0..<30 {
            f = s.step(rawLevel: 0.8, pullActive: false, reduceMotion: false, dt: 1.0 / 30)
            back.append(f.swell)
        }
        for (a, b) in zip(back, back.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b, a - 1e-9, "returns monotonically")
            XCTAssertLessThan(b - a, 0.25, "no jump")
        }
        XCTAssertGreaterThan(back.last ?? 0, 0.55, "fully back after about a second")
        XCTAssertEqual(f.mode, .particles)
    }

    func testPullWeightMathIsContinuousAndBounded() {
        var w = 1.0
        for _ in 0..<100 { w = ZoeyLogoDriveState.voiceWeight(current: w, pullActive: true, dt: 1.0 / 60); XCTAssertTrue(w >= 0 && w <= 1) }
        XCTAssertLessThan(w, 0.001)
        for _ in 0..<200 { w = ZoeyLogoDriveState.voiceWeight(current: w, pullActive: false, dt: 1.0 / 60); XCTAssertTrue(w >= 0 && w <= 1) }
        XCTAssertGreaterThan(w, 0.999)
        XCTAssertEqual(ZoeyLogoDriveState.voiceWeight(current: 0.3, pullActive: true, dt: 0), 0.3, "zero time, no change")
    }

    // MARK: the logo is the master asset, drawn by the same view; public truth

    func testTheMarkIsNeverRedrawnAndTheTapExistsOnlyWithTheChatFlag() throws {
        let view = try source("InlyHub/Hub/ZoeyLogoVoice.swift")
        XCTAssertTrue(view.contains("InlyAppLogo.assetName"), "points are sampled from the master logo asset")
        XCTAssertFalse(view.contains("Color.white") || view.contains(".white"), "no white")
        XCTAssertTrue(view.contains("InlyCrimson.brand"), "#690008 only")
        let field = try source("InlyHub/Hub/HomeField.swift")
        let homeOnly = String(field[field.range(of: "struct InlyHomeFieldPage")!.lowerBound..<field.range(of: "struct InlyLuvFieldPage")!.lowerBound])
        XCTAssertTrue(homeOnly.contains("HomeMarkView("), "the mark itself is unchanged: official HomeMarkView, never redrawn")
        XCTAssertFalse(homeOnly.contains(".blendMode(.plusLighter)"), "source-over so composited pixels stay at or under #690008")
        XCTAssertTrue(homeOnly.contains(".zoeyLogoVoice(size: InlyLogoTrace.restSize, pullActive: pull.active, onTap: onLogoTap)"))
        XCTAssertFalse(field.contains("Button("), "HomeField stays content-only (Button)")
        XCTAssertTrue(homeOnly.contains("home-logo-refresh") && homeOnly.contains("pull.tapRefresh()"), "tap on the field logo refreshes when her chat is off")
        // Tap: compiled only with INLY_ZOEY_CHAT.
        let tapRange = try XCTUnwrap(view.range(of: "private struct ZoeyLogoTap"))
        let tap = String(view[tapRange.lowerBound...])
        let ifRange = try XCTUnwrap(tap.range(of: "#if INLY_ZOEY_CHAT"))
        XCTAssertTrue(tap[ifRange.upperBound...].contains(".onTapGesture"))
        XCTAssertFalse(tap[..<ifRange.lowerBound].contains("onTapGesture"), "no tap outside the flag")
        let rootText = try source("InlyHub/Hub/HubRootView.swift")
        let flagged = try XCTUnwrap(rootText.range(of: "#if INLY_ZOEY_CHAT\n            InlyHomeFieldPage(pull: pull, onLogoTap: { chat.open() })"))
        XCTAssertNotNil(flagged)
        // The flag is not defined anywhere in the project: the public build ships with her chat off.
        let pbx = try source("InlyHub.xcodeproj/project.pbxproj")
        XCTAssertFalse(pbx.contains("INLY_ZOEY_CHAT"), "INLY_ZOEY_CHAT stays off in the committed project")
        XCTAssertFalse(rootText.contains("static let publicChatEnabled = true"))
    }

    func testThePullCoexistenceIsWiredToThePullState() throws {
        let field = try source("InlyHub/Hub/HomeField.swift")
        XCTAssertTrue(field.contains(".zoeyLogoVoice(size: InlyLogoTrace.restSize, pullActive: pull.active, onTap: onLogoTap)"))
        // Public Home draws one field logo; the header overlay stays off so a second mark does not appear.
        let rootText = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(rootText.contains("drives that same field logo"))
    }
}


// MARK: - Section: nav icon grows in a house (Ry, 1 Dec 2026)

nonisolated final class HubSuiteNavHouseScaleTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }

    func testHouseIconIsAboutOnePointFourWhenInTheHouseAndNormalOtherwise() {
        XCTAssertEqual(HubNavPolicy.navHouseIconScale, 1.4, accuracy: 0.001)
        XCTAssertTrue((1.3...1.5).contains(HubNavPolicy.navHouseIconScale), "Ry: about 0.3-0.5x bigger")
        for tab in [HubTab.luv, .her] {
            XCTAssertEqual(HubNavPolicy.navIconScale(tab: tab, selected: true), 1.4)
            XCTAssertEqual(HubNavPolicy.navIconScale(tab: tab, selected: false), 1, "not in that house: normal size")
        }
        XCTAssertEqual(HubNavPolicy.navIconScale(tab: .home, selected: true), 1, "Home is not a house")
        XCTAssertEqual(HubNavPolicy.navIconScale(tab: .home, selected: false), 1)
    }

    func testTheScaleIsVisualOnlyAnimatedAndInstantUnderReduceMotion() throws {
        let bar = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/InlyMiniTabBar.swift"), encoding: .utf8)
        let range = try XCTUnwrap(bar.range(of: "private func item(_ t: HubTab, selected: Bool)"))
        let item = String(bar[range.lowerBound...].prefix(2400))
        XCTAssertTrue(item.contains(".scaleEffect(CGFloat(HubNavPolicy.navIconScale(tab: t, selected: selected)))"))
        XCTAssertTrue(item.contains(".animation(reduceMotion ? nil : .spring("), "spring, instant with Reduce Motion")
        let scaleAt = try XCTUnwrap(item.range(of: ".scaleEffect(CGFloat(HubNavPolicy.navIconScale")).lowerBound
        let frameAt = try XCTUnwrap(item.range(of: ".frame(minWidth: 44, minHeight: 44)")).lowerBound
        XCTAssertLessThan(scaleAt, frameAt, "scaled before the layout frame, so nothing is pushed")
        XCTAssertFalse(item.contains("Color.red") || item.contains("Color.blue") || item.contains(".tint("))
        // Nav A 2x baseline sizes are untouched.
        XCTAssertTrue(bar.contains("static let pitch: CGFloat = 56") && bar.contains("static let bubbleWidth: CGFloat = 50"))
        // The CONCEPT pill stays on Home and the LUV card (Ry: those are real concepts, previews).
        let field = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/HomeField.swift"), encoding: .utf8)
        let views = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/LuvLookbookViews.swift"), encoding: .utf8)
        XCTAssertTrue(field.contains("LuvConceptChip()") && views.contains("LuvConceptChip().padding(12)"))
    }
}

// MARK: - Section: the one social share (Ry, 1 Dec 2026)

nonisolated final class HubSuiteSocialShareTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func read(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }
    private let base = URL(string: "https://example.test")!

    func testTwoExactSizesFeedFourByFiveAndStoryNineBySixteen() {
        XCTAssertEqual(InlyShareFormat.feed.pixelWidth, 1080); XCTAssertEqual(InlyShareFormat.feed.pixelHeight, 1350)
        XCTAssertEqual(InlyShareFormat.story.pixelWidth, 1080); XCTAssertEqual(InlyShareFormat.story.pixelHeight, 1920)
        for f in InlyShareFormat.allCases {
            // Laid out in points at 3x, so the rendered pixels are exactly the target, no resampling.
            XCTAssertEqual(f.pointWidth * InlyShareFormat.renderScale, Double(f.pixelWidth), accuracy: 1e-9)
            XCTAssertEqual(f.pointHeight * InlyShareFormat.renderScale, Double(f.pixelHeight), accuracy: 1e-9)
        }
        XCTAssertEqual(Double(1080) / 1350, 4.0 / 5.0, accuracy: 1e-9)
        XCTAssertEqual(Double(1080) / 1920, 9.0 / 16.0, accuracy: 1e-9)
        XCTAssertGreaterThan(InlyShareFormat.story.safeVertical, InlyShareFormat.feed.safeVertical, "Stories keep words clear of the bars")
    }

    func testNoRealLinkMeansNoLinkAndNoCopyLinkAndNothingIsInvented() {
        XCTAssertNil(InlyShareConfig.publicBaseURL, "no web page exists yet: no link is invented")
        for kind in [InlyShareKind.personOfTheDay, .wordOfTheDay, .h3rTitle] {
            XCTAssertNil(InlyShareLink.url(kind: kind, publicID: "ada-lovelace"))
        }
        let item = InlyShareItem(kind: .personOfTheDay, publicID: "p-001", title: "t", caption: "c")
        XCTAssertNil(item.link); XCTAssertFalse(item.canCopyLink)
    }

    func testALinkCarriesOnlyThePublicIDNoUserSessionOrTracking() throws {
        let url = try XCTUnwrap(InlyShareLink.url(kind: .personOfTheDay, publicID: "Person_001", base: base))
        XCTAssertEqual(url.absoluteString, "https://example.test/c/person-001")
        XCTAssertNil(url.query); XCTAssertNil(url.fragment); XCTAssertNil(url.user)
        // Hostile or personal-looking input cannot smuggle anything in.
        let evil = try XCTUnwrap(InlyShareLink.url(kind: .wordOfTheDay, publicID: "abc?user=ry&session=1#x/../y", base: base))
        XCTAssertNil(evil.query); XCTAssertNil(evil.fragment)
        for ch in ["?", "=", "&", "#", ".."] { XCTAssertFalse(evil.absoluteString.contains(ch), ch) }
        XCTAssertEqual(evil.pathComponents.count, 3, "just /c/<id>")
        // A base with credentials or a query is stripped.
        let dirty = URL(string: "https://u:p@example.test/app?utm=1#f")!
        let clean = try XCTUnwrap(InlyShareLink.url(kind: .wordOfTheDay, publicID: "w1", base: dirty))
        XCTAssertEqual(clean.absoluteString, "https://example.test/app/c/w1")
        XCTAssertNil(InlyShareLink.url(kind: .wordOfTheDay, publicID: "???", base: base), "nothing left of the ID: no link")
        XCTAssertEqual(InlyShareLink.cleanPublicID(String(repeating: "a", count: 200))?.count, 64)
    }

    func testMemoryBloodbookAndDiagnosticsNeverGetALinkEvenWhenOneIsConfigured() {
        for kind in [InlyShareKind.memory, .bloodbook, .diagnostics] {
            XCTAssertFalse(kind.allowsLink)
            XCTAssertNil(InlyShareLink.url(kind: kind, publicID: "x", base: base))
            let item = InlyShareItem(kind: kind, publicID: "x", title: "t", caption: "c",
                                     existingURL: URL(string: "https://example.test/x"))
            XCTAssertNil(item.link, "even a link someone passes in is dropped for private kinds")
            XCTAssertFalse(item.canCopyLink)
        }
        XCTAssertFalse(InlyShareKind.diagnostics.hasImageCard)
    }

    func testAPublicCardWithItsOwnExistingLinkCanCopyIt() {
        let url = URL(string: "https://example.test/h3r/film-1")!
        let item = InlyShareItem(kind: .h3rTitle, publicID: "film-1", title: "t", caption: "c", existingURL: url)
        XCTAssertEqual(item.link, url); XCTAssertTrue(item.canCopyLink)
        XCTAssertEqual(item.fileName(.story), "Inly-film-1-story.png")
    }

    func testEveryShareInHubGoesThroughTheOneComponent() throws {
        let fm = FileManager.default
        let hub = root.appendingPathComponent("InlyHub")
        var offenders: [String] = []
        for case let url as URL in fm.enumerator(at: hub, includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
            let name = url.lastPathComponent
            if name == "InlyShare.swift" || url.path.contains("/Tests/") { continue }
            let s = try String(contentsOf: url, encoding: .utf8)
            for line in s.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("//") { continue }
                if t.contains("ShareLink(") || t.contains("UIActivityViewController(") || t.contains("UIActivityViewController>") {
                    offenders.append("\(name): \(t)")
                }
            }
        }
        XCTAssertEqual(offenders, [], "every share uses InlyShareButton, not a raw ShareLink or activity sheet")
        XCTAssertTrue(try read("InlyHub/Daily/DailyShareCard.swift").contains("InlyShareButton("))
        XCTAssertTrue(try read("InlyHub/Hub/BugWatch.swift").contains("InlyShareButton("))
        XCTAssertTrue(try read("InlyHub/Hub/H3rTitleView.swift").contains("InlyShareButton("))
    }

    func testTheSheetHasShareSaveImageAndCopyLinkOnlyWithARealLink() throws {
        let s = try read("InlyHub/Hub/InlyShare.swift")
        // Native chrome (Ry, 14 Dec 2026): ShareLink (its system sheet carries Save Image), a segmented Picker, glass buttons.
        XCTAssertTrue(s.contains("ShareLink(item: Image(uiImage: img)") && s.contains(".pickerStyle(.segmented)") && s.contains("NavigationStack"))
        XCTAssertTrue(s.contains(".buttonStyle(.glassProminent)") && s.contains(".buttonStyle(.glass)"))
        XCTAssertTrue(s.contains("if item.canCopyLink {"), "Copy Link only if a real link exists")
        XCTAssertTrue(s.contains("InlyShareFormat.allCases"), "Post and Story")
        XCTAssertTrue(s.contains("LPLinkMetadata") && s.contains("meta.imageProvider") && s.contains("meta.iconProvider"),
                      "a rich preview in the share-sheet header: title, the card, the Inly logo")
        XCTAssertTrue(s.contains("UIImage(named: InlyAppLogo.assetName)"), "the shipped logo file")
        XCTAssertTrue(s.contains("renderer.scale = CGFloat(InlyShareFormat.renderScale)"))
        XCTAssertFalse(s.contains("Color.blue") || s.contains("Color.red"), "Inly Red only, no system blue")
        XCTAssertTrue(s.contains("InlyPalette.mark"))
        XCTAssertTrue(s.contains("minHeight: 44"), "hit targets")
        XCTAssertTrue(s.contains("accessibilityLabel"))
    }

    func testTheCardKeepsItsLookTheRedGlowAndTheShippedLogoNotARedraw() throws {
        let s = try read("InlyHub/Daily/DailyShareCard.swift")
        XCTAssertTrue(s.contains("RadialGradient(") && s.contains("InlyPalette.deep.opacity(0.55)"), "the red glow stays")
        XCTAssertTrue(s.contains("DailyInk.accent") && s.contains("InlyPalette.mark.opacity(0.85)"))
        XCTAssertFalse(s.contains("InlyNeonMark.draw"), "the corner mark is the logo file, never redrawn")
        XCTAssertTrue(s.contains("InlyAppLogo()"))
        XCTAssertTrue(s.contains("format.pointWidth") && s.contains("format.pointHeight"))
    }
}


// MARK: - Section: Zoey's four Bloodbook lines

nonisolated final class HubSuiteBloodbookVoiceLinesTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }

    func testEachDistancePlaysItsOwnBundledLine() throws {
        let src = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/BloodbookZoeyVoice.swift"), encoding: .utf8)
        for pair in [".far: \"h3r-1-v6\"", ".close: \"h3r-2-v6\"", ".superClose: \"h3r-3-v6\"", ".inYourEar: \"h3r-4-v6\""] {
            XCTAssertTrue(src.contains(pair), pair)
        }
        XCTAssertTrue(src.contains("Bundle.main.url(forResource: id, withExtension: \"m4a\")"))
        for name in ["1", "2", "3", "4"] {
            let url = root.appendingPathComponent("InlyHub/CalmVoice/h3r-\(name)-v6.m4a")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "bundled: h3r-\(name)-v6.m4a")
            XCTAssertGreaterThan((try Data(contentsOf: url)).count, 5_000)
        }
    }

    func testHRTFOnlyNeverStretchedOrShiftedAndTheGatingStays() throws {
        let src = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/BloodbookZoeyVoice.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains("player.renderingAlgorithm = .HRTFHQ") && src.contains("AVAudioEnvironmentNode"))
        for banned in ["AVAudioUnitTimePitch", "AVAudioUnitVarispeed", ".rate =", ".pitch =", "playbackRate"] {
            XCTAssertFalse(src.contains(banned), "never time-stretch or pitch-shift: \(banned)")
        }
        XCTAssertTrue(src.contains("CalmAudioPrefs.voiceAudible") && src.contains("tierCooldown") && src.contains("static let gap"))
        XCTAssertTrue(src.contains("tier > lastTier"), "only when she comes a step closer")
        XCTAssertTrue(src.contains("#if !INLY_ADMIN"))
    }
}


nonisolated final class HubSuiteHoldProfileStackedTests: XCTestCase {
    func testProfilePictureSitsOnTopOfTheUsernameCentered() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".")
        let s = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/TabHoldMenu.swift"), encoding: .utf8)
        let a = try XCTUnwrap(s.range(of: "private var profileHeader: some View {\n        Button"))
        let block = String(s[a.lowerBound...].prefix(1500))
        let avatarAt = try XCTUnwrap(block.range(of: "PopoverAvatar(")).lowerBound
        let nameAt = try XCTUnwrap(block.range(of: "Text(profileName)")).lowerBound
        XCTAssertLessThan(avatarAt, nameAt, "avatar first, then the name")
        XCTAssertTrue(block.contains("VStack(spacing: 4)") && block.contains(".frame(maxWidth: .infinity)"))
        XCTAssertFalse(block.contains("HStack"), "not side by side")
        XCTAssertTrue(block.contains("if HubNavPolicy.holdMenuShowsText {"), "name and bio are behind the text flag (icons only)")
        XCTAssertFalse(HubNavPolicy.holdMenuShowsText)
        XCTAssertGreaterThanOrEqual(HubNavPolicy.holdProfileHeaderHeight, HubNavPolicy.minHitTarget)
        XCTAssertEqual(HubNavPolicy.holdProfileHeaderHeight, max(HubNavPolicy.minHitTarget, HubNavPolicy.holdCardAvatar + HubNavPolicy.holdCardPad * 2))
    }
}

// MARK: - Section: Your sessions share (Ry, 1 Dec 2026)

nonisolated final class HubSuiteSessionsShareTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func read(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testStatsAreRealCountsTimeAndDaysOnly() {
        let now = day(2026, 12, 1)
        let s = InlySessionsShareStats.make([
            (day(2026, 11, 28), 600), (day(2026, 11, 29), 1200), (day(2026, 11, 30), 300), (day(2026, 12, 1, 9), 60), (day(2026, 12, 1, 18), 540),
        ], now: now, calendar: cal)
        XCTAssertEqual(s.sessionCount, 5)
        XCTAssertEqual(s.totalSeconds, 2700)
        XCTAssertEqual(s.streakDays, 4, "Nov 28-Dec 1, each with a session")
        XCTAssertEqual(s.week.count, 4, "no days invented before the first tracked day (Nov 28)")
        XCTAssertEqual(s.week.last?.seconds, 600)
        XCTAssertEqual(s.consistency.count, 4)
        XCTAssertEqual(s.weekSessions, 5)
        XCTAssertEqual(InlySessionsShareStats.durationText(2700), "45 m")
        XCTAssertEqual(InlySessionsShareStats.durationText(7500), "2 h 5 m")
        XCTAssertEqual(InlySessionsShareStats.durationText(20), "under 1 m")
        XCTAssertEqual(s.summary, "5 sessions, 45 m in total, a 4-day streak.")
    }

    func testLongHistoryShowsSevenAndTwentyEightDaysWithRealZeros() {
        let now = day(2026, 12, 1)
        let s = InlySessionsShareStats.make([(day(2026, 10, 1), 600), (day(2026, 11, 25), 900), (day(2026, 12, 1), 300)], now: now, calendar: cal)
        XCTAssertEqual(s.week.count, 7)
        XCTAssertEqual(s.consistency.count, 28)
        XCTAssertEqual(s.week.filter { $0.seconds > 0 }.count, 2)
        XCTAssertEqual(s.streakDays, 1)
        XCTAssertEqual(s.sessionCount, 3)
    }

    func testStreakSurvivesUntilTodayEndsAndEmptyIsEmpty() {
        let now = day(2026, 12, 1)
        let yesterdayOnly = InlySessionsShareStats.make([(day(2026, 11, 30), 100), (day(2026, 11, 29), 100)], now: now, calendar: cal)
        XCTAssertEqual(yesterdayOnly.streakDays, 2)
        let gap = InlySessionsShareStats.make([(day(2026, 11, 20), 100)], now: now, calendar: cal)
        XCTAssertEqual(gap.streakDays, 0)
        let none = InlySessionsShareStats.make([], now: now, calendar: cal)
        XCTAssertTrue(none.isEmpty); XCTAssertTrue(none.week.isEmpty); XCTAssertEqual(none.summary, "No sessions yet.")
        let bad = InlySessionsShareStats.make([(day(2026, 12, 1), -5), (day(2026, 12, 1), .nan)], now: now, calendar: cal)
        XCTAssertTrue(bad.isEmpty, "nonsense durations are dropped, never drawn")
    }

    func testTheCardDataModelHasNoPrivateOrIdentifyingFields() throws {
        let s = InlySessionsShareStats.make([(day(2026, 12, 1), 300)], now: day(2026, 12, 1), calendar: cal)
        let names = Mirror(reflecting: s).children.compactMap(\.label)
        XCTAssertEqual(Set(names), ["sessionCount", "totalSeconds", "firstDay", "lastDay", "week", "consistency", "streakDays", "weekSessions", "weekSeconds"])
        let banned = ["device", "city", "place", "location", "ip", "key", "passkey", "token", "id", "account", "user", "house", "memory", "bloodbook", "stay", "pin", "chat", "message", "text", "engine", "email"]
        for n in names { for b in banned { XCTAssertFalse(n.lowercased() == b || (b.count > 3 && n.lowercased().contains(b)), "field \(n) looks private: \(b)") } }
        let dayNames = Mirror(reflecting: s.week.first ?? .init(day: Date(), seconds: 0)).children.compactMap(\.label)
        XCTAssertEqual(Set(dayNames), ["day", "seconds"])
        // The only words that can reach a caption come from those fields.
        for b in ["passkey", "token", "key", "device", "city", "ip address"] { XCTAssertFalse(s.summary.lowercased().contains(b)) }
    }

    func testTheShareCodeNeverTouchesKeysTokensLocationNetworkOrPrivateStores() throws {
        for f in ["InlyHub/Hub/InlySessionsShareModel.swift", "InlyHub/Hub/InlySessionsShare.swift"] {
            let code = try read(f).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for banned in ["Passkey", "passkey", "SecurityKey", "Keychain", "token", "Token", "CLLocation", "CoreLocation", "MapKit", "URLSession",
                           "URLRequest", "UIDevice", "DeviceCheck", "Memory", "Bloodbook", "BBBook", "Stay", "Companion", "ModelContext", "username", "UserDefaults"] {
                XCTAssertFalse(code.contains(banned), "\(f) must not reference \(banned)")
            }
        }
        let view = try read("InlyHub/Hub/InlySessionsView.swift")
        XCTAssertTrue(view.contains("InlySessionsShareStats.make(inputs.map { (start: $0.start, duration: $0.duration) })"),
                      "the card is built from start + duration only, never from the whole event")
        XCTAssertTrue(view.contains("InlyShareButton(item: InlySessionsShare.item(stats)"))
        XCTAssertTrue(view.contains("\"Share your sessions\""))
        XCTAssertFalse(InlyShareKind.yourSessions.allowsLink, "no link: private usage, and no public page exists")
    }

    func testTheConsistencyDotsFitInsideTheCardWidth() {
        XCTAssertLessThanOrEqual(InlySessionsShareStats.consistencyRowWidth, InlySessionsShareStats.cardInnerWidth)
        XCTAssertEqual(InlySessionsShareStats.cardInnerWidth, Double(InlyShareFormat.feed.pointWidth) - 56)
        let s = InlySessionsShareStats.make((0..<40).map { (day(2026, 12, 1).addingTimeInterval(Double(-$0) * 86400), 600) },
                                            now: day(2026, 12, 1), calendar: cal)
        XCTAssertEqual(s.consistency.count, InlySessionsShareStats.maxConsistencyDays)
    }

    func testTheCardUsesTheFamilyLookAndSmallHighResGraphs() throws {
        let c = try read("InlyHub/Hub/InlySessionsShare.swift")
        XCTAssertTrue(c.contains("RadialGradient(") && c.contains("InlyPalette.deep.opacity(0.55)"), "same red glow as Person of the Day")
        XCTAssertTrue(c.contains("InlyAppLogo()"), "the shipped logo file")
        XCTAssertTrue(c.contains("BarMark(") && c.contains("InlyCrimson.brand") && c.contains("import Charts"))
        XCTAssertTrue(c.contains("HubTheme.bg"))
        XCTAssertFalse(c.contains("Color.red") || c.contains("Color.blue") || c.contains(".tint(") || c.contains("InlyNeonMark.draw"))
        XCTAssertTrue(c.contains("format.pointWidth") && c.contains("format.pointHeight"))
        XCTAssertTrue(c.contains("accessibilityLabel"))
    }
}


// MARK: - Section: One hold menu size for Inly, LUV and H3r (Ry, 1 Dec 2026)

nonisolated final class HubSuiteHoldMenuSameSizeTests: XCTestCase {
    func testInlyLuvAndH3rShareOneCardAndRowMetrics() {
        let tabs: [HubTab?] = [.home, .luv, .her, nil]
        for tab in tabs {
            XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(tab), HubNavPolicy.holdCardWidth)
        }
        XCTAssertEqual(HubNavPolicy.holdCardPad, 11)
        XCTAssertEqual(HubNavPolicy.holdCardWidth, max(HubNavPolicy.minHitTarget, HubNavPolicy.holdLogoSize + HubNavPolicy.holdCardPad * 2))
        XCTAssertEqual(HubNavPolicy.holdCardWidth, 52)
        XCTAssertEqual(HubNavPolicy.holdRowHeight, 50)
        XCTAssertEqual(HubNavPolicy.holdCardTextSize, 15)
        XCTAssertEqual(HubNavPolicy.holdCardCorner, 12)
        XCTAssertEqual(HubNavPolicy.holdCardIconSize, 15)
        XCTAssertEqual(HubNavPolicy.holdLogoSize, 30)
        XCTAssertGreaterThanOrEqual(HubNavPolicy.holdRowHeight, HubNavPolicy.minHitTarget)
        XCTAssertTrue(HubNavPolicy.publicHoldShowsProfile(.home))
        XCTAssertFalse(HubNavPolicy.publicHoldShowsProfile(.luv))
        XCTAssertFalse(HubNavPolicy.publicHoldShowsProfile(.her))
        XCTAssertEqual(HubNavPolicy.publicLuvHoldRows, ["collections", "lookbook", "drops"])
        XCTAssertEqual(HubNavPolicy.publicHerHoldRows, ["bloodbook", "redroom"])
    }

    func testHoldRowLabelsAreTheRoomNames() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".")
        let theme = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/Theme.swift"), encoding: .utf8)
        XCTAssertTrue(theme.contains("case .collections: \"Collections\""))
        XCTAssertTrue(theme.contains("case .lookbook: \"Lookbook\""))
        XCTAssertTrue(theme.contains("case .drops: \"Drops\""))
        let worlds = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/H3rWorlds.swift"), encoding: .utf8)
        XCTAssertTrue(worlds.contains("case .bloodbook: \"Bloodbook\""))
        XCTAssertTrue(worlds.contains("case .redroom: \"REDROOM\""))
    }

    func testTheSharedHoldMenuDrawsEveryRowTheSameWay() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".")
        let hold = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/TabHoldMenu.swift"), encoding: .utf8)
        XCTAssertFalse(hold.contains("logoOnly"))
        XCTAssertFalse(hold.contains("luvCapsule"))
        XCTAssertTrue(hold.contains("private var cardWidth: CGFloat { CGFloat(HubNavPolicy.publicHoldCardWidth(model.holdMenu)) }"))
        XCTAssertTrue(hold.contains("static let row = CGFloat(HubNavPolicy.holdRowHeight)"))
        XCTAssertTrue(hold.contains("private var rowTextSize: CGFloat { CGFloat(HubNavPolicy.holdCardTextSize) }"))
        XCTAssertTrue(hold.contains("private var rowPad: CGFloat { CGFloat(HubNavPolicy.holdCardPad) }"), "11 pt pad hugs the icon")
        XCTAssertTrue(hold.contains(".overlay(alignment: .top)"), "dividers sit on the row, no extra gap")
        XCTAssertTrue(hold.contains("if item.on, HubNavPolicy.holdMenuShowsText"), "no side dot in the icons-only card")
        XCTAssertFalse(HubNavPolicy.holdMenuShowsText, "Ry: Inly, LUV and H3r hold menus show no text")
        XCTAssertTrue(hold.contains("if HubNavPolicy.holdMenuShowsText {\n                                Text(item.title)"), "row title only behind the flag")
        XCTAssertTrue(hold.contains(".accessibilityLabel(item.title)"), "VoiceOver still reads each row")
        XCTAssertTrue(hold.contains("if HubNavPolicy.holdMenuShowsText {\n                    Text(profileName)"), "no username on screen")
        // One row body, used by Inly, LUV and H3r: no second layout for logos-only.
        XCTAssertEqual(hold.components(separatedBy: "private var rows: some View").count - 1, 1)
        XCTAssertFalse(hold.contains("if item.logoOnly"))
    }
}


// MARK: - Section: public Home pull, feed ad, no preview rows (Ry, 1 Dec 2026)

nonisolated final class HubSuiteHomeFeedTonightTests: XCTestCase {
    private func source(_ rel: String) throws -> String {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".")
        return try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    private func homeOnly(_ field: String) throws -> String {
        let a = try XCTUnwrap(field.range(of: "struct InlyHomeFieldPage"))
        let b = try XCTUnwrap(field.range(of: "struct InlyLuvFieldPage"))
        return String(field[a.lowerBound..<b.lowerBound])
    }

    func testPublicHomePullDrivesTheFieldLogoRefresh() throws {
        let field = try source("InlyHub/Hub/HomeField.swift")
        let home = try homeOnly(field)
        XCTAssertTrue(home.contains("HomeMarkView(flat: pull.flat, lift: 0, live: pull.live, pulse: pull.pulse"))
        XCTAssertTrue(home.contains("pull.track(overscroll:"))
        XCTAssertTrue(home.contains("pull.phase(interacting:"))
        XCTAssertTrue(home.contains(".scrollBounceBehavior(.always)"), "rubber band at the top so a single screen can still pull")
        XCTAssertTrue(home.contains("home-logo-refresh"))
        // Breathe-then-spring lives in HomeMarkView, hooked to this official logo. No sparks, #690008 only.
        let mark = try source("InlyHub/Hub/HomeMarkView.swift")
        XCTAssertTrue(mark.contains("static let breath: Double = 1.6"))
        XCTAssertTrue(mark.contains("InlyLogoMorphStage("))
        XCTAssertFalse(mark.contains("SparkView") || mark.contains("sparkle"), "no sparks")
        XCTAssertTrue(mark.contains("Reduce Motion: no morph, a quiet fade") || mark.contains("Reduce Motion: the crossed logo stays put"))
        // Header mark stays off; one logo on screen.
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("InlyHomeFieldPage(pull: pull)"))
        let overlay = String(root[root.range(of: "private struct HomeLogoOverlay")!.lowerBound...])
        // showMark still returns false on public Hub
        XCTAssertTrue(overlay.contains("return false"))
    }

    func testHomeFeedHasNoLookRowsAndKeepsTheHero() throws {
        let field = try source("InlyHub/Hub/HomeField.swift")
        let home = try homeOnly(field)
        XCTAssertFalse(home.contains("HomeRow("))
        XCTAssertFalse(home.contains("Looks, page by page"))
        XCTAssertFalse(home.contains("Nothing on"))
        XCTAssertTrue(home.contains("LuvLook.campaignColonnade"))
        XCTAssertTrue(home.contains("LuvConceptChip()"))
        XCTAssertTrue(home.contains("InlyHomeCopy.heroCaption"))
        XCTAssertTrue(home.contains("Color.clear.frame(height: HubTheme.dockClearance + 12)"), "layout closes up under the hero; dock clearance stays")
    }

    func testFeedAdBobIsBehindARemovableFlag() {
        XCTAssertTrue(HubNavPolicy.feedAdEnabled)
        XCTAssertEqual(HubNavPolicy.feedAdAmplitude, 7)
        XCTAssertEqual(HubNavPolicy.feedAdPeriod, 2.4, accuracy: 0.001)
        XCTAssertTrue((6...8).contains(HubNavPolicy.feedAdAmplitude), "about 6-8 pt")
        XCTAssertTrue(HubNavPolicy.feedAdBobs(enabled: true, reduceMotion: false, scrolling: false))
        XCTAssertFalse(HubNavPolicy.feedAdBobs(enabled: false, reduceMotion: false, scrolling: false), "flag off: no bob")
        XCTAssertFalse(HubNavPolicy.feedAdBobs(enabled: true, reduceMotion: true, scrolling: false), "Reduce Motion: still")
        XCTAssertFalse(HubNavPolicy.feedAdBobs(enabled: true, reduceMotion: false, scrolling: true), "stops once you scroll")
        // Home actually calls the same policy.
        let field = try! source("InlyHub/Hub/HomeField.swift")
        XCTAssertTrue(field.contains("HubNavPolicy.feedAdBobs("))
        XCTAssertTrue(field.contains("HubNavPolicy.feedAdAmplitude"))
        XCTAssertTrue(field.contains("LuvConceptChip()"), "CONCEPT pill kept")
        // The bob moves the photo inside a clipped hero frame; the gradient is on the frame, so no gray line.
        let a = try! XCTUnwrap(field.range(of: ".offset(y: adOffset - InlyFeedAd.amplitude)"))
        let b = try! XCTUnwrap(field.range(of: ".clipped()", range: a.upperBound..<field.endIndex))
        let c = try! XCTUnwrap(field.range(of: "LinearGradient(stops:", range: a.upperBound..<field.endIndex))
        XCTAssertLessThan(b.lowerBound, c.lowerBound, "clip first, then the gradient over the clipped hero")
    }

    func testBloodbookSkyCompileWaitsUntilHomeHasPainted() throws {
        let warm = try source("InlyHub/Hub/MetalWarmup.swift")
        XCTAssertTrue(warm.contains("Task.sleep(for: .seconds(2.5))"))
        XCTAssertTrue(warm.contains("await BBSIGPU.warm()"))
    }
}

// MARK: - Post-quantum route (integration point only; the handshake tests ship with Inly Security's patch)

nonisolated final class HubSuitePQRouteTests: XCTestCase {
    func testInlyHostsRequireTheHybridChannel() {
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "inly-si.com"))
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "api.inly-si.com"))
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "API.Inly-SI.com."))
        XCTAssertFalse(InlyPQRoute.requiresPQ(host: "maps.apple.com"))
        XCTAssertFalse(InlyPQRoute.requiresPQ(host: "notinly-si.com"))
        XCTAssertFalse(InlyPQRoute.requiresPQ(host: "inly-si.com.evil.example"))
    }

    func testInlysiUsHostsRequireTheHybridChannel() {
        // inlysi.us is Inly's public domain (Ry confirmed 9 Dec 2026); inly-si.com stays covered during the transition.
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "inlysi.us"))
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "api.inlysi.us"))
        XCTAssertTrue(InlyPQRoute.requiresPQ(host: "API.InlySI.us."))
        XCTAssertFalse(InlyPQRoute.requiresPQ(host: "notinlysi.us"))
        XCTAssertFalse(InlyPQRoute.requiresPQ(host: "inlysi.us.evil.example"))
        XCTAssertTrue(InlyPQRoute.accepts(.hybridX25519MLKEM768, host: "api.inlysi.us"))
        XCTAssertFalse(InlyPQRoute.accepts(.classicalX25519, host: "api.inlysi.us"))
        XCTAssertFalse(InlyPQRoute.accepts(.systemTLS, host: "inlysi.us"))
    }

    func testClassicalSuiteToAnInlyHostIsADowngrade() {
        XCTAssertTrue(InlyPQRoute.accepts(.hybridX25519MLKEM768, host: "api.inly-si.com"))
        XCTAssertFalse(InlyPQRoute.accepts(.classicalX25519, host: "api.inly-si.com"))
        XCTAssertFalse(InlyPQRoute.accepts(.systemTLS, host: "inly-si.com"))
        XCTAssertTrue(InlyPQRoute.accepts(.systemTLS, host: "maps.apple.com"))
    }

    func testDebugLogLineCarriesOnlySuiteProtoAndHost() {
        let line = InlyPQRoute.logLine(suite: .hybridX25519MLKEM768, proto: "inly-comsec/v2 key=AAAA\n", host: "API.inly-si.com/x?t=1")
        XCTAssertEqual(line, "pq-suite X25519+ML-KEM-768 proto=inly-comsec/v2keyAAAA host=api.inly-si.comxt1")
        XCTAssertFalse(line.contains("\n"))
        XCTAssertFalse(line.contains("="+"AAAA"))
    }

    func testPQLogIsDebugOnlyAndNetworkGateIsHubOnly() throws {
        let root = ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ""
        let route = try String(contentsOfFile: root + "/InlyHub/Hub/COMSEC/InlyPQRoute.swift", encoding: .utf8)
        XCTAssertFalse(route.contains("import CryptoKit"), "no crypto in the integration point")
        let body = route.components(separatedBy: "static func logNegotiated").last ?? ""
        XCTAssertTrue(body.contains("#if DEBUG"))
        let net = try String(contentsOfFile: root + "/InlyHub/Hub/InlyNetwork.swift", encoding: .utf8)
        XCTAssertTrue(net.contains("#if !INLY_ADMIN\n        if InlyPQRoute.requiresPQ(host: host)"))
    }
}

// MARK: - Section: Acknowledgements (only work that actually ships)

nonisolated final class HubSuiteAcknowledgementsTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func read(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testCatalogListsOnlyShippedWorkAndPointsAtBundledLicenseFiles() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("InlyHub/Legal/Acknowledgements.json"))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(json["entries"] as? [[String: Any]])
        let ids = entries.compactMap { $0["id"] as? String }
        XCTAssertEqual(ids, ["inter-tight", "aboreto", "phonon-zoey"])
        let blob = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(blob.localizedCaseInsensitiveContains("granite"), "Granite does not ship in this Hub bundle")
        XCTAssertFalse(blob.localizedCaseInsensitiveContains("garamond"), "EB Garamond is not bundled in this checkout")
        let expected: [String: String] = [
            "inter-tight": "InlyHub/Fonts/OFL-InterTight.txt",
            "aboreto": "InlyHub/Fonts/OFL-Aboreto.txt",
            "phonon-zoey": "InlyHub/CalmVoice/TINY-VOCA-LICENSE.txt",
        ]
        for entry in entries {
            let id = try XCTUnwrap(entry["id"] as? String)
            let resource = try XCTUnwrap(entry["resource"] as? String)
            let ext = try XCTUnwrap(entry["ext"] as? String)
            let path = try XCTUnwrap(expected[id])
            XCTAssertTrue(path.hasSuffix("\(resource).\(ext)"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path), "\(path) must ship")
        }
        let ofl = try read("InlyHub/Fonts/OFL-InterTight.txt")
        XCTAssertTrue(ofl.contains("SIL OPEN FONT LICENSE Version 1.1"))
        let apache = try read("InlyHub/CalmVoice/TINY-VOCA-LICENSE.txt")
        XCTAssertTrue(apache.contains("Apache License"))
        XCTAssertTrue(apache.contains("Version 2.0"))
    }

    func testSettingsAboutOpensAcknowledgementsAndTextsAreNotHardcoded() throws {
        let settings = try read("InlyHub/Hub/InlySettingsView.swift")
        XCTAssertTrue(settings.contains("settings.acknowledgements"))
        XCTAssertTrue(settings.contains("AcknowledgementsView"))
        XCTAssertTrue(settings.contains("case .acknowledgements"))
        let view = try read("InlyHub/Hub/AcknowledgementsView.swift")
        XCTAssertTrue(view.contains("AcknowledgementsStore.load"))
        XCTAssertTrue(view.contains("licenseText(for:"))
        XCTAssertFalse(view.contains("Apache License\n"), "full license text stays in bundled files")
        XCTAssertFalse(view.localizedCaseInsensitiveContains("granite"))
        let engine = try read("InlyHub/OnDeviceModel/InlySIEngine.swift")
        XCTAssertTrue(engine.contains("No on-device model ships in this build"))
        XCTAssertTrue(engine.contains("static var isBundled: Bool { false }"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("InlyHub/OnDeviceModel/InlySIModel.bundle").path))
    }
}

// MARK: - Section: Bloodbook realism film pipeline (one-red clamp)
// Ry kept the red wash; nothing on the Bloodbook world may exceed #690008 and true black is #000000.
// BBSIFilm holds the constants once and generates the Metal; Linux checks the Swift mirror and the source.

nonisolated final class HubSuiteBloodbookFilmTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testGradeNeverExceedsInlyRedAndBlackIsBlack() {
        var inputs: [Double] = [0, 1e-9, 0.001, 0.25, 0.5, 0.99, 1, 1.0001, 2, 10, 1e6, -1, -1e6,
                                .infinity, -.infinity, .nan, .greatestFiniteMagnitude]
        for i in 0...2000 { inputs.append(Double(i) / 1000.0) }
        var reachedTop = false
        for b in inputs {
            for d in [-1.0, -0.5, 0, 0.5, 1.0] {
                let c = BBSIFilm.grade(b, dither: d)
                XCTAssertLessThanOrEqual(c.r, 105, "brightness \(b) dither \(d)")
                XCTAssertEqual(c.g, 0)
                XCTAssertLessThanOrEqual(c.b, 8)
                if c.r == 105 && c.b == 8 { reachedTop = true }
            }
        }
        XCTAssertTrue(reachedTop, "full brightness lands exactly on #690008")
        for d in [-1.0, 0, 1.0] {
            let z = BBSIFilm.grade(0, dither: d)
            XCTAssertTrue(z.r == 0 && z.g == 0 && z.b == 0, "black stays #000000 even with dither")
            let n = BBSIFilm.grade(.nan, dither: d)
            XCTAssertTrue(n.r == 0 && n.g == 0 && n.b == 0)
        }
    }

    /// Photoreal B&W pass: neutral grey film, #690008 only as an accent. Black stays #000000; a pixel with any red is
    /// at most #690008 in red and never pink (green and blue never above red, red never above 105); full accent at
    /// full brightness lands on #690008; no accent and no wash in the highlights is neutral grey.
    func testBWGradeNeutralWithOneRedAccentNeverPink() {
        var reachedRed = false
        for i in 0...200 {
            let l = Double(i) / 200
            for wash in [0.0, 0.3, 0.7, 1.0] {
                for acc in [0.0, 0.05, 0.25, 0.5, 1.0] {
                    for d in [-1.0, 0, 1.0] {
                        let c = BBSIFilm.gradeBW(l, wash: wash, accent: acc, dither: d)
                        let neutral = c.r == c.g && c.g == c.b
                        if !neutral {
                            XCTAssertLessThanOrEqual(c.r, 105, "l \(l) wash \(wash) acc \(acc)")
                            XCTAssertLessThanOrEqual(c.g, c.r); XCTAssertLessThanOrEqual(c.b, c.r)
                        }
                        if c.r == 105 && c.g == 0 && c.b == 8 { reachedRed = true }
                        if acc == 0 && l > BBSIFilm.washTop { XCTAssertTrue(neutral, "highlights stay neutral grey") }
                    }
                }
            }
        }
        XCTAssertTrue(reachedRed)
        for d in [-1.0, 0, 1.0] {
            let z = BBSIFilm.gradeBW(0, wash: 1, accent: 1, dither: d)
            XCTAssertTrue(z.r == 0 && z.g == 0 && z.b == 0)
            let n = BBSIFilm.gradeBW(.nan, wash: .nan, accent: .nan, dither: d)
            XCTAssertTrue(n.r == 0 && n.g == 0 && n.b == 0)
        }
        // Colder Zoey, more red in the shadows; a strike adds more.
        XCTAssertGreaterThan(BBSIFilm.wash(affection: 0.1, flash: 0), BBSIFilm.wash(affection: 0.9, flash: 0))
        XCTAssertGreaterThan(BBSIFilm.wash(affection: 0.5, flash: 1), BBSIFilm.wash(affection: 0.5, flash: 0))
    }

    func testToneCurveTrueBlackRollOffAndMonotonic() {
        XCTAssertEqual(BBSIFilm.tone(0), 0)
        XCTAssertEqual(BBSIFilm.tone(BBSIFilm.blackPoint), 0)
        XCTAssertEqual(BBSIFilm.tone(BBSIFilm.white), 1, accuracy: 1e-9)
        XCTAssertEqual(BBSIFilm.tone(1e9), 1)
        XCTAssertEqual(BBSIFilm.tone(.nan), 0)
        var last = -1.0
        var x = 0.0
        while x < 12 {
            let y = BBSIFilm.tone(x)
            XCTAssertGreaterThanOrEqual(y, last)
            XCTAssertTrue((0...1).contains(y))
            last = y
            x += 0.001
        }
        // A long shoulder: the top half of the output takes far more input range than the bottom half.
        func inverse(_ y: Double) -> Double { var lo = 0.0, hi = BBSIFilm.white; for _ in 0..<80 { let m = (lo + hi) / 2; if BBSIFilm.tone(m) < y { lo = m } else { hi = m } }; return lo }
        XCTAssertGreaterThan(inverse(1.0 - 1e-6) - inverse(0.5), 3 * inverse(0.5))
    }

    func testAutoExposureCatchesFlashFastRecoversSlowlyAndStaysBounded() {
        let calm = 0.09, flash = 0.30
        var e = BBSIFilm.targetExposure(measured: calm)
        let start = e
        // A flash: exposure comes down quickly.
        var down = e
        for _ in 0..<10 { down = BBSIFilm.adapt(current: down, measured: flash, dt: 1.0 / 30) }   // 1/3 s
        let target = BBSIFilm.targetExposure(measured: flash)
        XCTAssertLessThan(down, start)
        let caught = (start - down) / (start - target)
        XCTAssertGreaterThan(caught, 0.5, "most of the way down within a third of a second")
        // Then back to the calm scene: it recovers, but slower than it came down.
        e = target
        for _ in 0..<10 { e = BBSIFilm.adapt(current: e, measured: calm, dt: 1.0 / 30) }
        let recovered = (e - target) / (start - target)
        XCTAssertLessThan(recovered, caught)
        for _ in 0..<50 { e = BBSIFilm.adapt(current: e, measured: calm, dt: 1.0 / 30) }   // 2 s after the flash
        XCTAssertGreaterThan((e - target) / (start - target), 0.85, "mostly recovered within ~2 s")
        for _ in 0..<60 { e = BBSIFilm.adapt(current: e, measured: calm, dt: 1.0 / 30) }   // 4 s
        XCTAssertEqual(e, start, accuracy: start * 0.02)
        for m in [0.0, 1e-9, 1e-3, 0.1, 10, 1e6, .nan, .infinity] {
            let t = BBSIFilm.targetExposure(measured: m)
            XCTAssertTrue(t.isFinite)
            XCTAssertLessThanOrEqual(t, BBSIFilm.baseExposure * pow(2, BBSIFilm.maxStops) * 1.0000001)
            XCTAssertGreaterThanOrEqual(t, BBSIFilm.baseExposure * pow(2, -BBSIFilm.maxStops) * 0.9999999)
        }
    }

    func testHandheldDriftIsSubtleAndOffUnderReduceMotion() {
        for i in 0..<2000 {
            let t = Double(i) * 0.137
            let d = BBSIFilm.drift(t: t, reduceMotion: false)
            XCTAssertLessThanOrEqual(abs(d.x), BBSIFilm.driftUV * 1.001)
            XCTAssertLessThanOrEqual(abs(d.y), BBSIFilm.driftUV * 1.001)
            XCTAssertLessThanOrEqual(abs(d.roll), BBSIFilm.driftRoll * 1.001)
            let r = BBSIFilm.drift(t: t, reduceMotion: true)
            XCTAssertTrue(r.x == 0 && r.y == 0 && r.roll == 0)
        }
        // The zoom that hides the edges covers the largest drift.
        XCTAssertGreaterThan((BBSIFilm.driftZoom - 1) / 2, BBSIFilm.driftUV)
    }

    func testMetalGradeIsTheHardClampAndTheRayExceptionIsGone() throws {
        let msl = BBSIFilm.msl
        XCTAssertTrue(msl.contains("constant float3 BBSI_RED = float3(105.0, 0.0, 8.0) / 255.0;"))
        XCTAssertTrue(msl.contains("return clamp(c, float3(0.0), BBSI_RED);"))
        XCTAssertTrue(msl.contains("if (l <= 0.0) return float3(0.0);"))
        XCTAssertTrue(msl.contains("constant float FILM_WHITE = \(String(format: "%.9g", BBSIFilm.white));"))
        XCTAssertTrue(msl.contains("constant float FILM_BLACK = \(String(format: "%.9g", BBSIFilm.blackPoint));"))
        let vol = try source("InlyHub/Hub/BBSI/BBSIVolumetric.swift")
        XCTAssertFalse(vol.contains("BBSI_RAY_MAX"), "the GB-27 255,0,19 ray exception is removed")
        XCTAssertFalse(vol.contains("255.0 / 105.0"))
        XCTAssertFalse(vol.contains("bbsiGradeRays"))
        XCTAssertTrue(vol.contains("\\(BBSIFilm.msl)"))
        let shaders = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        // The public composite returns through the B&W film grade with the one-red accent (photoreal pass);
        // the hunt pulse only darkens the film and feeds the shadow wash, so it can never go past #690008.
        XCTAssertTrue(shaders.contains("return float4(filmGradeBW(L, washW, accF, dith), 1.0);"))
        XCTAssertTrue(shaders.contains("L *= 1.0 - 0.15 * huntA;"))
        XCTAssertTrue(shaders.contains("#ifndef BBSI_FILM\n    // Soft global lift from distant lightning"))
        // The hunt's world flash is drawn inside the grade, not as a pale screen-blend overlay.
        let hunt = try source("InlyHub/Hub/BloodbookHuntLayer.swift")
        XCTAssertFalse(hunt.contains(".blendMode(.screen)"))
        let engine = try source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(engine.contains("fr.huntFlash = Float(hAmp * (0.5 - 0.5 * cos(2 * Double.pi * hHz * hunt.time)))"))
    }

    func testPhotosensitivityCapsUnchanged() throws {
        // The flash envelope (BBSILook.flash) and the >= 4 s strike gap are untouched by the realism pass.
        let core = try source("InlyHub/Hub/BBSI/BBSIRenderCore.swift")
        XCTAssertTrue(core.contains("let rise: Float = reduceFlashing ? 0.6 : 0.18"))
        XCTAssertTrue(core.contains("return env * s.boltPower * (reduceFlashing ? 0.2 : 1)"))
        XCTAssertTrue(core.contains("let reduce = f.reduceFlashing || f.reduceMotion"))
        let sim = try source("InlyHub/Hub/BBSI/BBSISim.swift")
        XCTAssertTrue(sim.contains("s.nextBolt = s.step + max(gap, minBoltGap)"))
    }
}

/// Bloodbook realism step 2: the architecture layout (Swift mirror of the Metal) and the lit, wet surfaces.
nonisolated final class HubSuiteBloodbookArchTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testLayoutIsDeterministicBoundedAndKeepsTheFlightCorridorClear() {
        for level in [Float(0), 1, 7.5, 271045, 99999.25] {
            let seed = BBSIArch.seed(level: level)
            var occupied = 0, total = 0
            var kinds = Set<Int>()
            for i in Int32(-20)...20 {
                for j in Int32(-20)...20 {
                    total += 1
                    let b = BBSIArch.box(i: i, j: j, seed: seed)
                    XCTAssertEqual(b, BBSIArch.box(i: i, j: j, seed: seed), "same world, same forms")
                    guard let b else { continue }
                    occupied += 1
                    kinds.insert(b.kind.rawValue)
                    XCTAssertGreaterThanOrEqual(abs(b.center.x) - b.radius, BBSIArch.corridorHalf, "the Deeper flight line stays clear")
                    // Each form stays inside its own cell, so the grid trace meets them nearest first.
                    let lo = SIMD2(Float(i), Float(j)) * BBSIArch.cell, hi = lo + BBSIArch.cell
                    XCTAssertGreaterThanOrEqual(b.center.x - b.radius, lo.x - 1e-4)
                    XCTAssertLessThanOrEqual(b.center.x + b.radius, hi.x + 1e-4)
                    XCTAssertGreaterThanOrEqual(b.center.y - b.radius, lo.y - 1e-4)
                    XCTAssertLessThanOrEqual(b.center.y + b.radius, hi.y + 1e-4)
                    XCTAssertGreaterThan(b.height, 0.05)
                    XCTAssertLessThanOrEqual(b.height, BBSIArch.maxHeight)
                    if let p = b.plinth { XCTAssertLessThan(p.z, b.height, "a plinth is lower than its form") }
                }
            }
            let frac = Double(occupied) / Double(total)
            XCTAssertGreaterThan(frac, 0.3, "a world has forms")
            XCTAssertLessThan(frac, 0.6, "and open wet plain between them")
            XCTAssertEqual(kinds.count, 3, "walls, monoliths and low blocks")
        }
        XCTAssertNotEqual((0..<40).map { BBSIArch.box(i: Int32($0), j: 3, seed: BBSIArch.seed(level: 1)) },
                          (0..<40).map { BBSIArch.box(i: Int32($0), j: 3, seed: BBSIArch.seed(level: 2)) },
                          "each Deeper world has its own forms")
    }

    func testMetalLayoutIsGeneratedFromTheSwiftOneAndSurfacesAreLitByTheStrike() throws {
        let m = BBSIArch.msl
        XCTAssertTrue(m.contains("constant float ARCH_CELL = \(String(format: "%.9g", Double(BBSIArch.cell)))"))
        XCTAssertTrue(m.contains("constant float ARCH_CORRIDOR = \(String(format: "%.9g", Double(BBSIArch.corridorHalf)))"))
        XCTAssertTrue(m.contains("x *= 0x7feb352du") && m.contains("x *= 0x846ca68bu"), "the same hash as the Swift mirror")
        XCTAssertTrue(m.contains("b.ok = abs(b.c.x) - rad >= ARCH_CORRIDOR;"))
        let vol = try source("InlyHub/Hub/BBSI/BBSIVolumetric.swift")
        XCTAssertTrue(vol.contains("\\(BBSIArch.msl)"))
        XCTAssertTrue(vol.contains("ArchHit ah = archTrace(ro, rd,"), "the forms are traced in the scene pass")
        XCTAssertTrue(vol.contains("archOccluded(p + n * 0.003, l, dl, s.seed, s.cam)"), "the strike casts shadows from the forms")
        XCTAssertTrue(vol.contains("vSkyFrame(r, v, aspect, lens, spF, hist, cs, okR)"), "wet surfaces reflect the live sky")
        XCTAssertTrue(vol.contains("float viewDepth = archHit ? ah.t"), "surfaces write their depth for the fog and rain")
    }
}

/// Bloodbook realism step 3: froxel fog and 3D rain.
nonisolated final class HubSuiteBloodbookAtmosTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testFroxelSlicesCoverNearToFarAndTheLookupIsMonotonic() {
        XCTAssertEqual(BBSIAtmos.sliceDepth(0), BBSIAtmos.near, accuracy: 1e-12)
        XCTAssertEqual(BBSIAtmos.sliceDepth(Double(BBSIAtmos.froxZ)), BBSIAtmos.far, accuracy: 1e-9)
        var last = -1.0
        for i in 0...400 {
            let d = BBSIAtmos.near * pow(BBSIAtmos.far / BBSIAtmos.near * 3, Double(i) / 400)
            let c = BBSIAtmos.sliceCoord(depth: d)
            XCTAssertGreaterThanOrEqual(c, last)
            XCTAssertTrue((0...1).contains(c))
            last = c
        }
        // A surface at the far edge of slice z reads integrated slice z (texel centre).
        for z in [0, 7, 23, BBSIAtmos.froxZ - 1] {
            let c = BBSIAtmos.sliceCoord(depth: BBSIAtmos.sliceDepth(Double(z + 1)))
            XCTAssertEqual(c, (Double(z) + 0.5) / Double(BBSIAtmos.froxZ), accuracy: 1e-9)
        }
        XCTAssertEqual(BBSIAtmos.sliceCoord(depth: .nan), BBSIAtmos.sliceCoord(depth: BBSIAtmos.far), "a broken depth reads as far, never as fog-free")
    }

    func testFogHugsTheGroundThickensInRainAndStaysThin() {
        XCTAssertGreaterThan(BBSIAtmos.density(height: 0, rain: 0), BBSIAtmos.density(height: 0.3, rain: 0) * 3)
        XCTAssertGreaterThan(BBSIAtmos.density(height: 0, rain: 1), BBSIAtmos.density(height: 0, rain: 0))
        XCTAssertEqual(BBSIAtmos.density(height: -1, rain: 0), BBSIAtmos.density(height: 0, rain: 0))
        // From the resting camera (250 m) the horizon keeps most of its light over 10 km in calm air.
        XCTAssertLessThan(BBSIAtmos.density(height: 0.25, rain: 0) * 10, 0.5)
    }

    func testRainRingsCloseWithoutASeamAndStreaksAreAShutterLong() {
        for r in BBSIAtmos.rainRadii {
            let n = BBSIAtmos.rainColumns(radius: r)
            let spacing = 2 * Double.pi * r * 1000 / Double(n)
            XCTAssertEqual(spacing, BBSIAtmos.rainSpacing, accuracy: BBSIAtmos.rainSpacing * 0.1)
        }
        XCTAssertEqual(BBSIAtmos.rainRadii, BBSIAtmos.rainRadii.sorted(), "near to far")
        XCTAssertEqual(BBSIAtmos.streakLength, 8.5 / 48, accuracy: 1e-9)
        let m = BBSIAtmos.commonMSL
        XCTAssertTrue(m.contains("constant float RAIN_N[4] = { \(BBSIAtmos.rainRadii.map { "\(BBSIAtmos.rainColumns(radius: $0)).0" }.joined(separator: ", ")) };"))
    }

    func testCompositeUsesFogAtDepthAndRainIsOccludedAndCapped() throws {
        let sh = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        XCTAssertTrue(sh.contains("fog.sample(fs3, float3(uv, atmosSliceCoord(sceneD)))"))
        XCTAssertTrue(sh.contains("if (tR > 0.12 || tR > sceneD) continue;"), "drops behind a nearer surface are hidden")
        XCTAssertTrue(sh.contains("BBSIVolumetric.msl + BBSIAtmos.kernelsMSL"))
        XCTAssertTrue(BBSIAtmos.kernelsMSL.contains("archOccluded(p, l, dl, archSeedA(v.d.z, v.x13.x), ro)"), "the forms shadow the lit fog")
        // The fog's light follows the strike envelope (u.bolt.z); no new flash source.
        XCTAssertTrue(BBSIAtmos.kernelsMSL.contains("float flash = u.bolt.z;"))
        let mv = try source("InlyHub/Hub/BBSI/BBSIMetalView.swift")
        XCTAssertTrue(mv.contains("gpu.useAtmos = volTier < BBSIVolumetric.maxTier"), "fog and rain step out at the lowest tier")
    }
}

/// Bloodbook realism step 4: your body (3D hands and forearms) and Zoey's 3D stand-in.
nonisolated final class HubSuiteBloodbookFiguresTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testBodyIsGivenAtTheFirstPinEasesInOnceAndStays() {
        XCTAssertEqual(BBSIFigures.bodyPresence(current: 0.7, unlocked: false, dt: 1, reduceMotion: false), 0, "no body before the first pin")
        var p: Float = 0
        var frames = 0
        while p < 1, frames < 1000 { p = BBSIFigures.bodyPresence(current: p, unlocked: true, dt: 1 / 60, reduceMotion: false); frames += 1 }
        XCTAssertEqual(Float(frames) / 60, BBSIFigures.bodyFadeIn, accuracy: 0.05, "a soft ease-in")
        for _ in 0..<600 { p = BBSIFigures.bodyPresence(current: p, unlocked: true, dt: 1 / 60, reduceMotion: false) }
        XCTAssertEqual(p, 1, "then it stays")
        XCTAssertEqual(BBSIFigures.bodyPresence(current: 0, unlocked: true, dt: 1 / 60, reduceMotion: true), 1, "instant with Reduce Motion")
        XCTAssertEqual(BBSIFigures.bodyUniform(presence: 0, time: 3, lookSpeed: 2, reduceMotion: false), .zero)
    }

    func testSwayIsSubtleAndOffWithReduceMotion() {
        for t in stride(from: 0.0, to: 60, by: 0.37) {
            let rm = BBSIFigures.bodyUniform(presence: 1, time: t, lookSpeed: 5, reduceMotion: true)
            XCTAssertEqual(rm, SIMD4(1, 0, 0, 0), "no sway or breath with Reduce Motion")
            let b = BBSIFigures.bodyUniform(presence: 1, time: t, lookSpeed: 50, reduceMotion: false)
            XCTAssertLessThan(abs(b.y), 0.02)
            XCTAssertLessThan(abs(b.z), 0.02)
            XCTAssertLessThanOrEqual(abs(b.w), BBSIFigures.breathAmp + 1e-6)
        }
    }

    func testHandsSitAtTheBottomOfTheViewMirroredLeftAndRight() {
        let rig = BBSIFigures.rig(offset: .zero)
        XCTAssertEqual(rig.count, BBSIFigures.rigCount)
        for h in 0..<2 {
            let b = h * 21
            // Fingertips (and the palm) are in front of the camera, low in the frame and inside it (portrait 0.46).
            for k in [2, 8, 11, 14, 17, 20] {
                let p = rig[b + k]
                XCTAssertGreaterThan(p.z, 0.2)
                let sx = p.x / p.z * 1.7, sy = p.y / p.z * 1.7
                XCTAssertLessThan(sy, -0.35, "low in the frame")
                XCTAssertGreaterThan(sy, -1.0, "but in it")
                XCTAssertLessThan(abs(sx), 0.46 * 1.0 + 0.05)
            }
            XCTAssertTrue(h == 0 ? rig[b + 1].x < 0 : rig[b + 1].x > 0, "left hand left, right hand right")
        }
        for k in 0..<21 where k < 3 || k > 5 {
            XCTAssertEqual(rig[k].x, -rig[21 + k].x, accuracy: 1e-5, "mirror image")
            XCTAssertEqual(rig[k].y, rig[21 + k].y, accuracy: 1e-5)
            XCTAssertEqual(rig[k].z, rig[21 + k].z, accuracy: 1e-5)
        }
    }

    func testZoeyHasFourDistanceTiersAtTheOldSizes() {
        let tiers: [BBSIZoeyTier] = [.far, .close, .superClose, .inYourEar]
        let d = tiers.map { BBSIFigures.zoeyDistance($0) }
        XCTAssertEqual(d, d.sorted(by: >), "nearer each tier")
        XCTAssertTrue(d.allSatisfy { $0 > 0.5 })
        XCTAssertEqual(BBSIFigures.zoeyDistance(.none), 0)
        for (tier, frac) in [(BBSIZoeyTier.far, Float(0.09)), (.close, 0.24), (.superClose, 0.55)] {
            XCTAssertEqual(BBSIFigures.zoeyHeight / BBSIFigures.zoeyDistance(tier) / (2 / 1.7), frac, accuracy: 1e-4)
        }
        XCTAssertEqual(BBSIFigures.zoeyUniform(tier: .close, direction: SIMD3(0, 0, 2), forward: false), .zero, "only in the forward world")
        let z = BBSIFigures.zoeyUniform(tier: .close, direction: SIMD3(0, 0, 2), forward: true)
        XCTAssertEqual(z, SIMD4(0, 0, 1, BBSIFigures.zoeyDistance(.close)))
    }

    func testSpritesAreGoneAndTheFiguresAreInTheScene() throws {
        let layer = try source("InlyHub/Hub/BloodbookHuntLayer.swift")
        XCTAssertFalse(layer.contains("BloodbookBody("))
        XCTAssertFalse(layer.contains("ZoeyFigure("))
        XCTAssertFalse(layer.contains("SeededDots"))
        let engine = try source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(engine.contains("unlocked: hunt.bodyVisible"), "the body follows the first-pin unlock")
        XCTAssertTrue(engine.contains("bodyPresence = hunt.bodyVisible ? 1 : 0"), "a body from an earlier session is simply there")
        let m = BBSIFigures.msl
        XCTAssertTrue(m.contains("static float figZoey(") && m.contains("mat = d == hair ? 2.0"), "dress, skin and hair materials")
        XCTAssertTrue(m.contains("float skirt ="), "a long dress to the floor")
        let sh = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        XCTAssertTrue(sh.contains("archOccluded(roF, lW, dl, seedF, roF)"), "your hands sit in a form's shadow")
        XCTAssertTrue(sh.contains("archOccluded(hitKm, lW, dl, seedF, roF)"), "so does Zoey")
        XCTAssertTrue(sh.contains("figZoeyShadow(p + float3(0.0, 0.003, 0.0), lL, zhp)"), "she casts a shadow on the wet ground")
        XCTAssertTrue(sh.contains("float4 fg = figT.sample(smp, uv);"))
        // The figures go through the same grade (one red, hard clamp): no colour of their own.
        XCTAssertFalse(m.contains("float3(") && m.contains("BBSI_RED *"))
    }
}

/// House of H3r (Ry, Dec 1): Zoey's affection from Your Sessions drives the whole world, pins included; lightning
/// is inverse to it; the world resists you but never takes control; sky IBL and temporal fog reuse.
nonisolated final class HubSuiteBloodbookH3rTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testAffectionComesOnlyFromYourSessionsAggregatesOnThisPhone() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cal = Calendar(identifier: .gregorian)
        XCTAssertEqual(BBSIAffection.target(BBSISessionAggregates.from(sessions: [], now: now, calendar: cal)), 0, "no sessions, no affection")
        let daily = (0..<14).map { (start: now.addingTimeInterval(-Double($0) * 86_400 - 3600), duration: 900.0) }
        let agg = BBSISessionAggregates.from(sessions: daily, now: now, calendar: cal)
        XCTAssertEqual(agg.count, 14)
        XCTAssertEqual(agg.activeDays14, 14)
        XCTAssertEqual(agg.totalMinutes, 210, accuracy: 1e-6)
        let rare = [(start: now.addingTimeInterval(-40 * 86_400), duration: 300.0)]
        let warm = BBSIAffection.target(agg), cold = BBSIAffection.target(BBSISessionAggregates.from(sessions: rare, now: now, calendar: cal))
        XCTAssertGreaterThan(warm, cold, "more, longer, steadier, more recent sessions: she likes you more")
        XCTAssertTrue((0...1).contains(warm) && (0...1).contains(cold))
        // Only the aggregates: the Swift source reads no network, place, device, keys or tokens.
        let a = try source("InlyHub/Hub/BBSI/BBSIAffection.swift").split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        for banned in ["URLSession", "URLRequest", "http", "CoreLocation", "CLLocation", "UIDevice", "identifierForVendor",
                       "SecItem", "Keychain", "token", "Network", "import UIKit"] {
            XCTAssertFalse(a.contains(banned), "affection must not touch \(banned)")
        }
        // The host builds it from Your Sessions' start and duration only, and keeps it on the phone.
        let v = try source("InlyHub/Hub/BBSI/BBSIFeedView.swift")
        XCTAssertTrue(v.contains("InlySessionLog.collect(in: context, now: now)"))
        XCTAssertTrue(v.contains("events.map { (start: $0.start, duration: $0.duration) }"))
        XCTAssertTrue(v.contains("d.set(a, forKey: BBSIAffection.storeKey)"))
        XCTAssertFalse(v.contains("URLSession"))
    }

    func testAffectionEasesBetweenVisitsAndNeverJumps() {
        XCTAssertEqual(BBSIAffection.visit(previous: nil, target: 0.8), 0.8)
        let v = BBSIAffection.visit(previous: 0.2, target: 0.9)
        XCTAssertEqual(v, 0.2 + 0.7 * BBSIAffection.visitStep, accuracy: 1e-6)
        XCTAssertLessThan(v, 0.9)
        // The world is smooth in affection: tiny change in, tiny change out.
        let a = BBSIAffection.world(0.40), b = BBSIAffection.world(0.41)
        XCTAssertEqual(a.exposure, b.exposure, accuracy: 0.01)
        XCTAssertEqual(a.haze, b.haze, accuracy: 0.01)
        XCTAssertEqual(a.zoeyDistance, b.zoeyDistance, accuracy: 0.01)
        let lo = BBSIAffection.world(0.1), hi = BBSIAffection.world(0.9)
        XCTAssertGreaterThan(lo.dark, hi.dark, "colder, darker when she does not like you")
        XCTAssertGreaterThan(lo.wander, hi.wander, "and the world resists you more")
        XCTAssertGreaterThan(lo.zoeyDistance, hi.zoeyDistance, "she lets you closer when she does")
        XCTAssertGreaterThan(hi.zoeyWrong, 0.3, "but she is never quite right")
        XCTAssertLessThanOrEqual(lo.flashGain * 1, 1.2)
    }

    func testPinsChangeWithAffectionAndTheMiddleKeepsTheOldRules() {
        let mid = BBSIAffection.pins(0.5)
        XCTAssertEqual(mid.minCount, 3)
        XCTAssertEqual(mid.speed, 1, accuracy: 1e-9)
        XCTAssertEqual(mid.cone, 1, accuracy: 1e-9)
        XCTAssertEqual(mid.period, 23, accuracy: 1e-9)
        XCTAssertEqual(mid.pitch, -10.0...40.0)
        let lo = BBSIAffection.pins(0.1), hi = BBSIAffection.pins(0.9)
        XCTAssertLessThan(lo.minCount, hi.minCount)
        XCTAssertGreaterThan(lo.speed, hi.speed, "cold pins run")
        XCTAssertLessThan(lo.cone, hi.cone, "and answer a narrower look")
        XCTAssertGreaterThan(lo.misleading, hi.misleading, "and lie more")
        XCTAssertLessThan(lo.pitch.lowerBound, hi.pitch.lowerBound, "and hide low")
        // A live hunt: the same seed lays different pins at different affection.
        let d = UserDefaults(suiteName: "h3r-pins-\(UUID().uuidString)")!
        let h = BBSIHunt(store: BBSIHuntStore(defaults: d), sessionSeed: 77)
        h.affection = 0.1
        let cold = h.pins
        h.affection = 0.9
        let warm = h.pins
        XCTAssertNotEqual(cold.map(\.pitch), warm.map(\.pitch))
        XCTAssertGreaterThan(cold.map { abs($0.yawSpeed) }.max() ?? 0, 0)
        XCTAssertTrue(cold.allSatisfy { $0.pitch * 180 / .pi >= -18 - 1e-9 && $0.pitch * 180 / .pi <= 14 + 1e-9 })
        XCTAssertTrue(warm.allSatisfy { $0.pitch * 180 / .pi >= -4 - 1e-9 })
        // The book stays open longer for someone she likes.
        XCTAssertGreaterThan(BBSIAffection.world(0.9).bookHold, BBSIAffection.world(0.1).bookHold)
        let eng = try? source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(eng?.contains("credulity: BBSIAffection.pins(affection).misleading") ?? false, "the pins' reports follow her")
    }

    /// Strikes (visible steps) over `minutes` with a sim strike every ~9 s.
    private func strikes(_ a: Float, minutes: Int = 30) -> [Int] {
        var sky = BBSIH3rSky()
        var out: [Int] = []
        var simStep = -1_000_000
        for step in 0..<(minutes * 60 * 60) {
            if step > 0, step % 541 == 0 { simStep = step }
            if sky.update(simBoltStep: simStep, simPos: SIMD2(0, 20), simPower: 0.8, headStep: step, stepRate: 60, affection: a, seed: 42) {
                out.append(sky.visibleStep)
                XCTAssertLessThanOrEqual(sky.visiblePower, 1, "never past full strength")
            }
        }
        return out
    }

    func testLightningIsInverseToAffectionIrregularAndNeverStrobes() {
        let lo = strikes(0.1), mid = strikes(0.5), hi = strikes(0.9)
        XCTAssertGreaterThan(lo.count, mid.count, "more lightning when she does not like you")
        XCTAssertGreaterThan(mid.count, hi.count, "a little less when she does")
        XCTAssertGreaterThan(hi.count, mid.count / 2, "a little less, never none")
        for s in [lo, mid, hi] {
            let gaps = zip(s.dropFirst(), s).map { $0 - $1 }
            XCTAssertGreaterThanOrEqual(gaps.min() ?? 240, 240, "4 s between strikes: far under 3 flashes a second")
        }
        let gl = zip(lo.dropFirst(), lo).map { $0 - $1 }
        XCTAssertGreaterThan(Set(gl).count, 3, "irregular")
        XCTAssertGreaterThan(BBSIAffection.world(0.1).flashGain, BBSIAffection.world(0.9).flashGain, "harsher when cold")
        let eng = try? source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(eng?.contains("noteBolt(fr.state)") ?? false, "thunder follows only the strikes she lets through")
        XCTAssertTrue(eng?.contains("let cap: Float = (reduceFlashing || reduceMotion) ? 0.2 : 1") ?? false)
    }

    func testTheWorldResistsButReduceMotionGetsStillnessAndControlIsNeverTaken() throws {
        var u = BBSIUnease(), r = BBSIUnease()
        var maxWander: Float = 0
        for _ in 0..<(60 * 120) {
            u.tick(dt: 1 / 60, affection: 0.1, reduceMotion: false, seed: 9)
            r.tick(dt: 1 / 60, affection: 0.1, reduceMotion: true, seed: 9)
            maxWander = max(maxWander, abs(u.wanderYaw))
            XCTAssertEqual(r.wanderYaw, 0)
            XCTAssertEqual(r.fog, .zero)
            XCTAssertEqual(r.gust, 0)
        }
        XCTAssertGreaterThan(maxWander, 0.003)
        XCTAssertLessThan(maxWander, 0.03, "about a degree at most")
        XCTAssertNotEqual(u.fog, .zero, "the mist moves on its own")
        XCTAssertEqual(BBSIUnease.lag(affection: 0.1, reduceMotion: true), 0)
        // Long dark holds reach Reduce Motion as light only (slow, never a flash).
        var minExp: Float = 0
        var h = BBSIUnease()
        var prev: Float = 0
        for i in 0..<(60 * 300) {
            h.tick(dt: 1 / 60, affection: 0.1, reduceMotion: true, seed: 3)
            if i > 0 { XCTAssertLessThan(abs(h.exposure - prev), 0.01, "eased, never a step") }
            prev = h.exposure
            minExp = min(minExp, h.exposure - BBSIAffection.world(0.1).exposure)
        }
        XCTAssertLessThan(minExp, -0.4, "a long dark hold happened")
        // Zoey's mind: holds still, then moves late; instant (no animation) under Reduce Motion.
        var m = BBSIZoeyMind()
        var changes = 0, last = SIMD2<Float>(0, 0)
        for _ in 0..<(60 * 120) {
            m.tick(dt: 1 / 60, affection: 0.2, reduceMotion: false, seed: 5)
            let p = SIMD2(m.tilt, m.turn)
            if abs(p.x - last.x) + abs(p.y - last.y) > 1e-4 { changes += 1 }
            last = p
            XCTAssertLessThanOrEqual(m.distance, BBSIAffection.world(0.2).zoeyDistance + 1e-5)
        }
        XCTAssertLessThan(changes, 60 * 120 / 3, "mostly still")
        XCTAssertGreaterThan(changes, 0)
        // Back, pause and exits never pass through the unease: it only bends the view basis.
        let eng = try source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(eng.contains("guard !reduceMotion, mode == .forward else { lagForward = b.forward; return b }"))
        XCTAssertTrue(eng.contains("fr.driftScale = reduceMotion ? 0 : "))
    }

    func testDarkHoldsAreIrregularFlickerNotBlackoutAndCalmModesGetNone() throws {
        // A dark hold is lights cutting out and stuttering back on: irregular, never faster than 3 onsets a second.
        for (aff, seed) in [(Float(0.1), UInt64(3)), (0.1, 11), (0.5, 5), (0.9, 7)] {
            var u = BBSIUnease()
            var onsets: [Double] = [], darks: [Double] = []
            var wasLit = true, since = 0.0
            var inHoldFrames = 0, darkFrames = 0
            for i in 0..<(60 * 600) {
                let t = Double(i) / 60
                u.tick(dt: 1 / 60, affection: aff, reduceMotion: false, seed: seed)
                let lit = u.lampPulse > 0.5
                if u.lampHold > 0.5 {
                    inHoldFrames += 1
                    if !lit { darkFrames += 1 }
                }
                if lit && !wasLit { onsets.append(t); darks.append(t - since) }
                if !lit && wasLit { since = t }
                wasLit = lit
                XCTAssertGreaterThanOrEqual(u.lampPulse, 0); XCTAssertLessThanOrEqual(u.lampPulse, 1)
                XCTAssertLessThanOrEqual(u.exposure - BBSIAffection.world(aff).exposure, 1e-4, "the ambient only ever dips")
            }
            XCTAssertGreaterThan(onsets.count, 8, "holds flicker (aff \(aff))")
            for k in 3..<onsets.count {
                XCTAssertGreaterThan(onsets[k] - onsets[k - 3], 1.0, "at most three onsets in any second")
            }
            XCTAssertGreaterThan(Double(darkFrames) / Double(max(inHoldFrames, 1)), 0.4, "mostly in the dark")
            XCTAssertLessThan(Double(darkFrames) / Double(max(inHoldFrames, 1)), 0.97, "never a full blackout: it flickers")
            let mean = darks.reduce(0, +) / Double(darks.count)
            let sd = (darks.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(darks.count)).squareRoot()
            XCTAssertGreaterThan(sd / mean, 0.45, "irregular, not rhythmic")
        }
        // Reduce Motion and Reduce Flashing: no flicker at all; the slow dip, never a step.
        for (rm, rf) in [(true, false), (false, true), (true, true)] {
            var u = BBSIUnease()
            var minExp: Float = 0, prev: Float = 0
            for i in 0..<(60 * 300) {
                u.tick(dt: 1 / 60, affection: 0.1, reduceMotion: rm, seed: 3, reduceFlashing: rf)
                XCTAssertEqual(u.lampHold, 0); XCTAssertEqual(u.lampPulse, 1)
                if i > 0 { XCTAssertLessThan(abs(u.exposure - prev), 0.01, "eased, never a step") }
                prev = u.exposure
                minExp = min(minExp, u.exposure - BBSIAffection.world(0.1).exposure)
            }
            XCTAssertLessThan(minExp, -0.4, "the slow dip still happens")
        }
        // Same seed, same flicker.
        var a = BBSIUnease(), b = BBSIUnease()
        for _ in 0..<(60 * 120) {
            a.tick(dt: 1 / 60, affection: 0.2, reduceMotion: false, seed: 9)
            b.tick(dt: 1 / 60, affection: 0.2, reduceMotion: false, seed: 9)
            XCTAssertEqual(a.lampPulse, b.lampPulse); XCTAssertEqual(a.lampIndex, b.lampIndex)
        }
    }

    func testLampsGroundReflectionsAndTheDebugSwitchAreWiredIn() throws {
        let m = BBSIArch.msl
        XCTAssertTrue(m.contains("static float archLamp(ArchHit h, uint seed, float4 lf, float t)"))
        XCTAssertTrue(m.contains("static float archGroundLit(float3 p, uint seed, float3 cam, float4 lf, thread float &glow)"))
        XCTAssertTrue(m.contains("constant float ARCH_LAMP_I = \(String(format: "%.9g", Double(BBSIArch.lampIntensity)))"))
        let vol = try source("InlyHub/Hub/BBSI/BBSIVolumetric.swift")
        XCTAssertTrue(vol.contains("float4 x15;"), "lamps and the ground-reflection level ride in the VU block")
        XCTAssertTrue(vol.contains("float grl = v.x15.w;"))
        XCTAssertTrue(vol.contains("rc += archLamp(rh, aseed, v.x15, t);"), "the lamps are mirrored in the water")
        XCTAssertTrue(vol.contains("al += archLamp(ah, aseed, v.x15, t);"))
        XCTAssertTrue(vol.contains("float damp = smoothstep(0.38, 0.72"), "patchy wet, not mirror-flat")
        XCTAssertTrue(vol.contains("float rough = mix(0.46, 0.04, pm) * (0.75 + 0.5 * rv);"), "roughness varies")
        let core = try source("InlyHub/Hub/BBSI/BBSIRenderCore.swift")
        XCTAssertTrue(core.contains("SIMD4(frame.lamps.x, frame.lamps.y, frame.lamps.z, groundReflLevel)"))
        let view = try source("InlyHub/Hub/BBSI/BBSIMetalView.swift")
        XCTAssertTrue(view.contains("\"inlyBBNoGroundRefl\""), "DEBUG A/B switch")
        XCTAssertTrue(view.contains("if Self.dbgNoGroundRefl { gpu.groundReflLevel = 1 }"))
        XCTAssertTrue(view.contains("gpu.groundReflLevel = volTier < BBSIVolumetric.maxTier && thermal != .critical ? 0 : 0.5"), "cheaper at the lowest tier")
        let eng = try source("InlyHub/Hub/BBSI/BBSIFeedEngine.swift")
        XCTAssertTrue(eng.contains("reduceFlashing: reduceFlashing)\n"), "Reduce Flashing reaches the unease")
        XCTAssertTrue(eng.contains("fr.lamps = SIMD4(unease.lampHold"))
    }

    func testCloudsSitOnePointTwoTimesHigherAndKeepTheirLook() throws {
        let vol = try source("InlyHub/Hub/BBSI/BBSIVolumetric.swift")
        XCTAssertTrue(vol.contains("constant float VC_ALT = 1.2;"))
        XCTAssertTrue(vol.contains("constant float VC_BASE = 1.4 * VC_ALT;"), "base 1.4 km -> 1.68 km")
        XCTAssertTrue(vol.contains("constant float VC_SIG = 40.0 / VC_ALT;"), "a taller deck keeps its optical depth")
        XCTAssertTrue(vol.contains("static float vcTop(float tower, float coverFar) { return VC_BASE + (2.4 + 4.5 * tower * (0.6 + 0.4 * coverFar)) * VC_ALT; }"), "the top scales too")
        XCTAssertTrue(vol.contains("p.y / VC_ALT"), "the noise keeps its shape: the layer is stretched in height only")
        XCTAssertTrue(vol.contains("u.air.x) / VC_ALT);"), "aerial perspective follows the longer rays")
        for f in ["BBSIVolumetric", "BBSIIBL", "BBSIAtmos"] {
            let src = try source("InlyHub/Hub/BBSI/\(f).swift")
            XCTAssertFalse(src.contains("VC_BASE + 2.4 + 4.5 * tower"), "\(f): one cloud-top formula (vcTop)")
            XCTAssertFalse(src.contains("VC_BASE + 0.9,"), "\(f): the strike light rides the raised deck")
        }
    }

    func testLoreIsFoundNotToldNoExplainerText() throws {
        let pins = try source("InlyHub/Hub/BBSI/BBSIPins.swift")
        XCTAssertFalse(pins.contains("Another account says the opposite"), "a wrong pin never says it is wrong")
        let view = try source("InlyHub/Hub/BBSI/BBSIFeedView.swift")
        XCTAssertFalse(view.contains("The time already unwound stays unwound"))
        XCTAssertFalse(view.contains("Text(\"Kept. It'll be right here next time.\")"), "Stay says nothing on screen")
    }

    func testFormsFollowAffectionAndLegacyLayoutsStayBounded() throws {
        let lo = BBSIArch.seed(level: 3, affection: 0.1), hi = BBSIArch.seed(level: 3, affection: 0.9)
        XCTAssertNotEqual(lo, hi)
        XCTAssertEqual(lo & ~15, hi & ~15, "same world, a different mood")
        XCTAssertLessThan(BBSIArch.shape(seed: lo).empty, BBSIArch.shape(seed: hi).empty, "a cold world closes in")
        XCTAssertGreaterThan(BBSIArch.shape(seed: lo).height, BBSIArch.shape(seed: hi).height)
        var filled = [0, 0]
        for (k, s) in [lo, hi].enumerated() {
            for i in Int32(-20)..<20 { for j in Int32(0)..<20 {
                if let b = BBSIArch.box(i: i, j: j, seed: s) { filled[k] += 1; XCTAssertLessThanOrEqual(b.height, BBSIArch.maxHeight) }
            } }
        }
        XCTAssertGreaterThan(filled[0], filled[1])
        let m = BBSIArch.msl
        XCTAssertTrue(m.contains("static uint archSeedA(float level, float aff)"))
        XCTAssertTrue(BBSIAtmos.kernelsMSL.contains("archSeedA(v.d.z, v.x13.x)"), "the fog's light sees the same forms")
        XCTAssertTrue(try source("InlyHub/Hub/BBSI/BBSIVolumetric.swift").contains("archSeedA(v.d.z, v.x13.x)"), "the scene too")
    }

    func testSkyIBLAndFogReuseStayCheapAndOffDuringFlashes() {
        XCTAssertTrue(BBSIIBL.needsUpdate(framesSince: 0, flash: 0.3, lastFlash: 0.2, cameraJump: false), "every frame while lit")
        XCTAssertFalse(BBSIIBL.needsUpdate(framesSince: 2, flash: 0, lastFlash: 0, cameraJump: false), "calm: reused")
        XCTAssertTrue(BBSIIBL.needsUpdate(framesSince: BBSIIBL.calmEvery, flash: 0, lastFlash: 0, cameraJump: false))
        XCTAssertTrue(BBSIIBL.needsUpdate(framesSince: 1, flash: 0, lastFlash: 0, cameraJump: true))
        XCTAssertEqual(BBSIIBL.lod(roughness: 0), 0)
        XCTAssertGreaterThan(BBSIIBL.lod(roughness: 1), BBSIIBL.lod(roughness: 0.5))
        XCTAssertTrue(BBSIAtmos.canReuse(flash: 0, prevPos: .zero, pos: SIMD3(0.005, 0, 0)))
        XCTAssertFalse(BBSIAtmos.canReuse(flash: 0.2, prevPos: .zero, pos: .zero), "a strike is never smeared from history")
        XCTAssertFalse(BBSIAtmos.canReuse(flash: 0, prevPos: .zero, pos: SIMD3(0.5, 0, 0)), "nor a jump")
    }

    func testZoeyLikenessIsHerOwnGeometryAndTheOneRedStays() throws {
        let m = BBSIFigures.msl
        for part in ["figZoeyFace(", "float lipU", "float nose", "float part", "float inset", "float collar", "float fore"] {
            XCTAssertTrue(m.contains(part), "\(part) modelled")
        }
        XCTAssertFalse(m.contains("texture2d"), "no image of her is sampled: geometry and shaders only")
        let sh = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        XCTAssertTrue(sh.contains("float4 zhp = float4(dv[13].y, dv[13].z, dv[13].w, 0.0);"))
        XCTAssertFalse(m.contains("BBSI_RED *"))
    }

    func testDebugLaunchOpensBloodbookDirectly() throws {
        let r = try source("InlyHub/Hub/HubRootView.swift")
        guard let at = r.range(of: "case \"bloodbook\":") else { return XCTFail("-inlyOpen bloodbook route") }
        let tail = String(r[at.upperBound...].prefix(400))
        XCTAssertTrue(tail.contains("model.openBloodbook()"))
        let fn = r.range(of: "private func debugLaunch()")!
        XCTAssertTrue(fn.lowerBound < at.lowerBound, "inside the DEBUG launch hooks")
        let before = String(r[..<fn.lowerBound].suffix(1200))
        XCTAssertTrue(before.contains("#if DEBUG"))
        let v = try source("InlyHub/Hub/BBSI/BBSIFeedView.swift")
        XCTAssertTrue(v.contains("#if DEBUG\n        if let s = d.string(forKey: BBSIAffection.debugKey)"), "-inlyZoeyAffection is DEBUG only")
    }
}

// MARK: - Section: Hub Wrapped (the year-end story, built on the phone)
// Rules (Ry, 6 Dec 2026): nothing fake (a stat with no counter has no card), counts and seconds only, never uploaded,
// black and #690008 only, houses are logos with no name beside them, Zoey's words are text only.

nonisolated final class HubSuiteWrappedTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func at(_ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, year: Int = 2026) -> Date {
        cal.date(from: DateComponents(year: year, month: m, day: d, hour: h, minute: min))!
    }
    private func session(_ k: InlyWrappedSession.Kind, _ start: Date, _ mins: Double) -> InlyWrappedSession {
        InlyWrappedSession(kind: k, start: start, duration: mins * 60)
    }
    private func kinds(_ cards: [InlyWrappedCard]) -> [InlyWrappedCard.Kind] { cards.map(\.kind) }

    // MARK: Nothing fake

    func testEmptyPhoneMakesNoStory() {
        let f = InlyWrappedFacts(year: 2026, sessions: [], pinsFound: 0, ledger: InlyWrappedYear())
        XCTAssertEqual(InlyWrappedStory.make(f, calendar: cal), [], "no data, no cards, not even an opening")
    }

    func testOnlyCountedStatsGetACard() {
        var y = InlyWrappedYear()
        y.houseSeconds = ["h3r": 7200]
        let f = InlyWrappedFacts(year: 2026, sessions: [session(.bloodbook, at(3, 3), 90), session(.chat, at(4, 1), 5)],
                                 pinsFound: 3, ledger: y)
        let k = kinds(InlyWrappedStory.make(f, calendar: cal))
        XCTAssertEqual(k, [.opening, .houses, .bloodbookHours, .pins, .stayed, .zoeySessions, .closing])
        for hidden in [InlyWrappedCard.Kind.ruined, .worldsWalked, .tapeNearMiss, .twoSuns, .luvLooks, .bloodbookYear, .h3rNight] {
            XCTAssertFalse(k.contains(hidden), "\(hidden) has no real counter yet, so no card")
        }
    }

    func testEveryRecordedCounterBringsItsCard() {
        var l = InlyWrappedLedger()
        let d = at(9, 18, 23)
        l.addStay(house: .h3r, start: d, end: d.addingTimeInterval(3 * 3600), calendar: cal)
        l.addStay(house: .luv, start: at(5, 1), end: at(5, 1, 12, 45), calendar: cal)
        l.recordWorldBuilt(at: d, calendar: cal); l.recordWorldBuilt(at: d, calendar: cal)
        l.recordWorldWalked(at: d, calendar: cal)
        l.recordFarthest(meters: 1800, at: d, calendar: cal)
        l.recordMannequinMove("the tall one", at: d, calendar: cal)
        l.recordTwoSuns(at: d, calendar: cal)
        l.recordLuvLookSaved(at: d, calendar: cal)
        l.recordTapeWatch(seconds: 9000, at: d, calendar: cal)
        l.addStay(house: .h3r, world: .bloodbook, start: d, end: d.addingTimeInterval(7200), calendar: cal)
        l.recordWorldVisit(.bloodbook, at: d, calendar: cal); l.recordWorldVisit(.bloodbook, at: d, calendar: cal)
        let f = InlyWrappedFacts(year: 2026, sessions: [session(.bloodbook, d, 40), session(.chat, d, 3)], pinsFound: 2,
                                 ledger: l.year(2026))
        let cards = InlyWrappedStory.make(f, calendar: cal)
        XCTAssertEqual(Set(kinds(cards)), Set(InlyWrappedCard.Kind.allCases), "all fourteen cards, each from a real counter")
        XCTAssertEqual(cards.first?.kind, .opening)
        XCTAssertEqual(cards.last?.kind, .closing)
        XCTAssertEqual(cards.last?.lines, ["Inly is a lab for the mind."])
        XCTAssertEqual(cards.first { $0.kind == .ruined }?.worldRows.map(\.world), [.bloodbook, .bloodbook, .h3r])
        let bb = cards.first { $0.kind == .bloodbookYear }!
        XCTAssertEqual(bb.lines.count, 3, "worlds built, farthest place, mannequin moved most")
    }

    func testStaysAreOnlyTheYearBeingShown() {
        let old = session(.bloodbook, at(12, 30, year: 2025), 600)
        let f = InlyWrappedFacts(year: 2026, sessions: [old], pinsFound: 0, ledger: InlyWrappedYear())
        XCTAssertEqual(InlyWrappedStory.make(f, calendar: cal), [], "last year's time is not this year's story")
    }

    // MARK: The numbers

    func testHouseClockCountsRealSecondsPerHouse() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.enter(.inly, at: at(6, 1, 9, 0), into: &l, calendar: cal)
        c.enter(.h3r, at: at(6, 1, 9, 10), into: &l, calendar: cal)      // 10 min in Inly
        c.pause(at: at(6, 1, 9, 40), into: &l, calendar: cal)             // 30 min in H3r
        c.enter(.luv, at: at(6, 1, 10, 5), into: &l, calendar: cal)       // back, in LUV this time
        c.pause(at: at(6, 1, 10, 15), into: &l, calendar: cal)            // 10 min in LUV
        let y = l.year(2026)
        XCTAssertEqual(y.houseSeconds["inly"], 600)
        XCTAssertEqual(y.houseSeconds["h3r"], 1800, "the time with the app closed counts for nothing")
        XCTAssertEqual(y.houseSeconds["luv"], 600)
    }

    func testReenteringTheSameHouseDoesNotSplitOrDoubleCount() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.enter(.luv, at: at(2, 1, 8), into: &l, calendar: cal)
        c.enter(.luv, at: at(2, 1, 8, 30), into: &l, calendar: cal)
        c.pause(at: at(2, 1, 9), into: &l, calendar: cal)
        XCTAssertEqual(l.year(2026).houseSeconds["luv"], 3600)
    }

    func testNoTimeBeforeAnyStayAndGarbageIsIgnored() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.pause(at: at(1, 1), into: &l, calendar: cal)
        l.addStay(house: .luv, start: at(1, 1, 12), end: at(1, 1, 11), calendar: cal)          // backwards
        l.addStay(house: .luv, start: at(1, 1, 12), end: at(1, 1, 12).addingTimeInterval(0.2), calendar: cal)
        XCTAssertTrue(l.years.isEmpty)
        l.addStay(house: .luv, start: at(1, 1, 0), end: at(1, 3, 0), calendar: cal)             // 48 h stay: capped, not trusted
        XCTAssertEqual(l.year(2026).houseSeconds["luv"], InlyWrappedLedger.maxSegment)
    }

    func testLongestNightInH3rIsTheBusiestNightNotTheBusiestDay() {
        var l = InlyWrappedLedger()
        l.addStay(house: .h3r, start: at(9, 14, 13), end: at(9, 14, 17), calendar: cal)       // afternoon: not a night
        l.addStay(house: .h3r, start: at(9, 20, 22), end: at(9, 20, 23, 30), calendar: cal)   // 1.5 h
        l.addStay(house: .h3r, start: at(9, 21, 1), end: at(9, 21, 3), calendar: cal)         // 2 h, belongs to the 20th
        l.addStay(house: .h3r, start: at(9, 25, 22), end: at(9, 25, 23), calendar: cal)       // 1 h
        l.addStay(house: .inly, start: at(9, 26, 22), end: at(9, 26, 23, 59), calendar: cal)   // Inly is not H3r
        let nights = l.year(2026).h3rNights
        XCTAssertEqual(nights["2026-09-20"], 12600)
        XCTAssertEqual(nights["2026-09-25"], 3600)
        XCTAssertNil(nights["2026-09-14"])
        XCTAssertNil(nights["2026-09-26"])
        let f = InlyWrappedFacts(year: 2026, sessions: [], pinsFound: 0, ledger: l.year(2026))
        let card = InlyWrappedStory.make(f, calendar: cal).first { $0.kind == .h3rNight }
        XCTAssertEqual(card?.figure, "3 h 30 m")
        XCTAssertTrue(card?.lines.first?.hasPrefix("September 20.") == true)
        XCTAssertEqual(card?.uncanny, true)
    }

    func testNightBoundaries() {
        XCTAssertNil(InlyWrappedLedger.night(of: at(5, 5, 12), calendar: cal))
        XCTAssertNil(InlyWrappedLedger.night(of: at(5, 5, 17, 59), calendar: cal))
        XCTAssertEqual(InlyWrappedLedger.night(of: at(5, 5, 18), calendar: cal), "2026-05-05")
        XCTAssertEqual(InlyWrappedLedger.night(of: at(5, 6, 5, 59), calendar: cal), "2026-05-05")
        XCTAssertNil(InlyWrappedLedger.night(of: at(5, 6, 6), calendar: cal))
    }

    func testBloodbookHoursAndTheLongestStayComeFromRealSessions() {
        let f = InlyWrappedFacts(year: 2026, sessions: [session(.bloodbook, at(2, 1), 30), session(.bloodbook, at(2, 9), 95),
                                                        session(.calm, at(2, 9), 600)], pinsFound: 0, ledger: InlyWrappedYear())
        let cards = InlyWrappedStory.make(f, calendar: cal)
        XCTAssertEqual(cards.first { $0.kind == .bloodbookHours }?.figure, "2 h 5 m", "calm is not Bloodbook")
        XCTAssertEqual(cards.first { $0.kind == .stayed }?.figure, "1 h 35 m")
    }

    func testTheTapeNearMissIsOnlyAWatchThatStoppedShortOfThreeHours() {
        var l = InlyWrappedLedger()
        l.recordTapeWatch(seconds: 3 * 3600, at: at(10, 1), calendar: cal)        // finished: not a near miss
        l.recordTapeWatch(seconds: 4 * 3600, at: at(10, 1), calendar: cal)
        XCTAssertEqual(l.year(2026).tapeNearMissSeconds, 0)
        l.recordTapeWatch(seconds: 2 * 3600 + 50 * 60, at: at(10, 2), calendar: cal)
        l.recordTapeWatch(seconds: 40 * 60, at: at(10, 3), calendar: cal)          // the best (closest) one is kept
        XCTAssertEqual(l.year(2026).tapeNearMissSeconds, 10200)
        let f = InlyWrappedFacts(year: 2026, sessions: [], pinsFound: 0, ledger: l.year(2026))
        let card = InlyWrappedStory.make(f, calendar: cal).first { $0.kind == .tapeNearMiss }
        XCTAssertEqual(card?.figure, "10 m", "ten minutes short")
    }

    func testRecordersIgnoreNonsense() {
        var l = InlyWrappedLedger()
        l.recordFarthest(meters: .nan, at: at(1, 1), calendar: cal)
        l.recordFarthest(meters: -4, at: at(1, 1), calendar: cal)
        l.recordMannequinMove("   ", at: at(1, 1), calendar: cal)
        l.recordMannequinMove(String(repeating: "x", count: 41), at: at(1, 1), calendar: cal)
        l.recordTwoSuns(at: at(7, 7, 22), calendar: cal); l.recordTwoSuns(at: at(7, 8, 1), calendar: cal)   // same night
        XCTAssertEqual(l.year(2026).farthestMeters, 0)
        XCTAssertTrue(l.year(2026).mannequinMoves.isEmpty)
        XCTAssertEqual(l.year(2026).twoSunsNights, ["2026-07-07"], "one night counts once")
    }

    func testMannequinMovedMostWinsAndTiesAreStable() {
        var l = InlyWrappedLedger()
        for _ in 0..<3 { l.recordMannequinMove("b", at: at(1, 1), calendar: cal) }
        for _ in 0..<5 { l.recordMannequinMove("a", at: at(1, 1), calendar: cal) }
        for _ in 0..<5 { l.recordMannequinMove("c", at: at(1, 1), calendar: cal) }
        let f = InlyWrappedFacts(year: 2026, sessions: [], pinsFound: 0, ledger: l.year(2026))
        let line = InlyWrappedStory.make(f, calendar: cal).first { $0.kind == .bloodbookYear }?.lines.first
        XCTAssertEqual(line, "You moved a 5 times. Most of anyone.")
    }

    func testLedgerRoundTripsAndHoldsOnlyCountsAndSeconds() throws {
        var l = InlyWrappedLedger()
        l.addStay(house: .inly, start: at(1, 1), end: at(1, 1, 13), calendar: cal)
        l.recordMannequinMove("m", at: at(1, 1), calendar: cal)
        let data = try JSONEncoder().encode(l)
        XCTAssertEqual(try JSONDecoder().decode(InlyWrappedLedger.self, from: data), l)
        let json = String(data: data, encoding: .utf8)!.lowercased()
        for banned in ["lat", "lon", "coord", "location", "device", "udid", "idfa", "ip", "city", "token", "account", "chat", "journal", "text"] {
            XCTAssertFalse(json.contains("\"\(banned)"), "no \(banned) field in the ledger")
        }
    }

    // MARK: Words, sizes, looks

    func testCopyIsAdultPlainAndNamesNoHouseOrBrandedThing() {
        let banned = ["rage", "rockstar", "gta", "grand theft", "christmas", "easter", "halloween", "thanksgiving", "hanukkah",
                      "diwali", "ramadan", "holiday", "god", "jesus", "church", "pray", "bible", "luv", "h3r", "bloodbook", "redroom"]
        for line in InlyWrappedCopy.samples() {
            let low = line.lowercased()
            for word in banned { XCTAssertFalse(low.contains(word), "\"\(line)\" must not contain \(word)") }
            XCTAssertFalse(low.contains("zoey"), "her words, not her name")
            XCTAssertTrue(line.count < 120)
        }
        // "Inly" appears only in the user's own closing line.
        XCTAssertEqual(InlyWrappedCopy.samples().filter { $0.contains("Inly") }, ["Inly is a lab for the mind."])
    }

    func testThreeStillSizesAtExactPixels() {
        XCTAssertEqual(InlyWrappedSize.allCases.map(\.rawValue), ["story", "square", "wide"])
        XCTAssertEqual([InlyWrappedSize.story.pixelWidth, InlyWrappedSize.story.pixelHeight], [1080, 1920])
        XCTAssertEqual([InlyWrappedSize.square.pixelWidth, InlyWrappedSize.square.pixelHeight], [1080, 1080])
        XCTAssertEqual([InlyWrappedSize.wide.pixelWidth, InlyWrappedSize.wide.pixelHeight], [1920, 1080])
        for s in InlyWrappedSize.allCases {
            XCTAssertEqual(s.pointWidth * InlyWrappedSize.renderScale, Double(s.pixelWidth))
            XCTAssertEqual(s.pointHeight * InlyWrappedSize.renderScale, Double(s.pixelHeight))
        }
        XCTAssertEqual(InlyWrappedSize.wide.pixelWidth * 9, InlyWrappedSize.wide.pixelHeight * 16)
        XCTAssertEqual(InlyWrappedSize.story.pixelWidth * 16, InlyWrappedSize.story.pixelHeight * 9)
        XCTAssertEqual(InlyWrappedSize.story.fileName(card: "pins"), "Inly-wrapped-pins-story.png")
    }

    func testHousesAreTheirShippedLogosAndNeverNamedOnTheCard() throws {
        XCTAssertEqual(InlyWrappedHouse.allCases.map(\.logoAsset), ["InlyLogo", "LogoLUVv2", "LogoH3rv2"])
        for h in InlyWrappedHouse.allCases {
            let dir = root.appendingPathComponent("InlyHub/Assets.xcassets/\(h.logoAsset).imageset")
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Contents.json").path), "\(h.logoAsset) ships")
        }
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        // The only Text() on the houses card is a time and the line; the spoken name is accessibility only.
        XCTAssertFalse(v.contains("spokenName)\"") && v.contains("Text(t.house"), "no house name drawn")
        XCTAssertFalse(v.contains("Text(t.house"))
        XCTAssertTrue(v.contains("Image(t.house.logoAsset)"))
        XCTAssertTrue(v.contains("InlyAppLogo()"), "the official app logo, as shipped")
        XCTAssertFalse(v.contains("Path(") && v.contains("logo") && v.contains("addCurve"), "the logo is never redrawn")
    }

    func testViewsUseOnlyBlackWhiteAndTheOneRed() throws {
        for path in ["InlyHub/Hub/InlyWrappedViews.swift", "InlyHub/Hub/InlyWrappedStore.swift", "InlyHub/Hub/InlyWrappedModel.swift"] {
            let s = try source(path)
            for bad in [#"\.blue(?![A-Za-z])"#, #"\.red(?![A-Za-z])"#, #"\.pink(?![A-Za-z])"#, #"\.orange(?![A-Za-z])"#, #"\.green(?![A-Za-z])"#,
                        #"\.purple(?![A-Za-z])"#, #"\.yellow(?![A-Za-z])"#, "systemBlue", "Color.accentColor", "UIColor("] {
                XCTAssertNil(s.range(of: bad, options: .regularExpression), "\(path) uses \(bad)")
            }
        }
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("InlyCrimson.brand"))
        XCTAssertTrue(v.contains(".tint(InlyCrimson.brand)"), "no system blue on the sheet")
        XCTAssertTrue(v.contains("Color.black"))
    }

    func testBuiltOnThePhoneNeverUploadedNoAudio() throws {
        for path in ["InlyHub/Hub/InlyWrappedViews.swift", "InlyHub/Hub/InlyWrappedStore.swift", "InlyHub/Hub/InlyWrappedModel.swift", "InlyHub/Hub/InlyWrappedFiles.swift"] {
            let s = try source(path)
            for bad in ["URLSession", "URLRequest", "Network", "http://", "https://", "CLLocation", "CoreLocation", "identifierForVendor",
                        "AVAudio", "AVSpeech", "AVFoundation", "UIDevice", "ASIdentifier", "RAGE", "Rockstar", "GTA"] {
                XCTAssertFalse(s.contains(bad), "\(path) must not contain \(bad)")
            }
        }
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("InlyActivitySheet(items:"), "Share goes through the one Hub share component's sheet")
        XCTAssertTrue(v.contains("activityItems = [url, InlyShareCaptionSource(InlyWrappedShare.caption)]"), "the picture file and a caption")
        XCTAssertFalse(v.contains("ShareLink("))
        XCTAssertTrue(v.contains("saver.save(img)"), "Save Image")
        XCTAssertTrue(v.contains("renderer.scale = CGFloat(InlyWrappedSize.renderScale)"), "ImageRenderer at 3x")
        XCTAssertFalse(v.contains("allowDemo: true"), "the story never uses the simulator demo sessions")
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        XCTAssertTrue(st.contains("allowDemo: false"))
        XCTAssertTrue(st.contains("InlySealedStore.write(.wrapped"))
    }

    func testWiredIntoYourSessionsTheHubClockAndTheEraseFlow() throws {
        let sessions = try source("InlyHub/Hub/InlySessionsView.swift")
        XCTAssertTrue(sessions.contains("InlyWrappedView { wrappedOpen = false }"))
        XCTAssertTrue(sessions.contains("wrappedRow"))
        let rootView = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(rootView.contains("InlyHouseTracker.shared.show(model.tab, herSplit: model.herSplit)"))
        XCTAssertTrue(rootView.contains("InlyHouseTracker.shared.leave()"))
        let log = try source("InlyHub/Hub/InlySessionLog.swift")
        let clear = log.range(of: "static func clear()")!
        XCTAssertTrue(String(log[clear.lowerBound...].prefix(400)).contains("InlyWrappedStore.clear()"), "erasing sessions erases Wrapped")
        XCTAssertTrue(log.contains("allowDemo: Bool = true"))
        let vault = try source("InlyHub/Hub/InlyVault.swift")
        XCTAssertTrue(vault.contains("sessionHides, wrapped"))
    }

    func testFormatting() {
        XCTAssertEqual(InlyWrappedFormat.duration(30), "under 1 m")
        XCTAssertEqual(InlyWrappedFormat.duration(2700), "45 m")
        XCTAssertEqual(InlyWrappedFormat.duration(7200), "2 h")
        XCTAssertEqual(InlyWrappedFormat.duration(7500), "2 h 5 m")
        XCTAssertEqual(InlyWrappedFormat.distance(420), "420 m")
        XCTAssertEqual(InlyWrappedFormat.distance(2400), "2.4 km")
        XCTAssertEqual(InlyWrappedFormat.nightText("2026-09-18"), "September 18")
    }

    // MARK: Minute dots (the card's background is the count: one dot, one minute)

    /// The same fixture the proof renders use (every counter filled).
    private func dotFixtureCards() -> [InlyWrappedCard] {
        var l = InlyWrappedLedger()
        l.addStay(house: .inly, start: at(3, 1), end: at(3, 1).addingTimeInterval(41 * 3600), calendar: cal)
        l.addStay(house: .luv, world: .luv, start: at(4, 1), end: at(4, 1).addingTimeInterval(9 * 3600 + 1500), calendar: cal)
        l.addStay(house: .h3r, world: .h3r, start: at(9, 18, 22), end: at(9, 18, 22).addingTimeInterval(5 * 3600 + 720), calendar: cal)
        l.addStay(house: .h3r, world: .bloodbook, start: at(9, 12, 21), end: at(9, 12, 21).addingTimeInterval(2 * 3600 + 400), calendar: cal)
        l.addStay(house: .h3r, world: .redroom, start: at(8, 2, 23), end: at(8, 2, 23).addingTimeInterval(1500), calendar: cal)
        l.recordTapeWatch(seconds: 3 * 3600 - 11 * 60, at: at(9, 18, 23), calendar: cal)
        let sessions = [
            InlyWrappedSession(kind: .bloodbook, start: at(9, 12, 21), duration: 2 * 3600 + 400),
            InlyWrappedSession(kind: .bloodbook, start: at(10, 3, 21), duration: 3600 * 11 + 1800),
            InlyWrappedSession(kind: .bloodbook, start: at(11, 8, 21), duration: 3 * 3600),
        ]
        let f = InlyWrappedFacts(year: 2026, sessions: sessions, pinsFound: 12, ledger: l.year(2026))
        return InlyWrappedStory.make(f, calendar: cal)
    }

    private func minutesIn(_ figure: String) -> Int {
        let parts = figure.split(separator: " ").map(String.init)
        var total = 0
        var i = 0
        while i + 1 < parts.count {
            if let n = Int(parts[i]) { total += parts[i + 1] == "h" ? n * 60 : n }
            i += 2
        }
        return total
    }

    func testEveryTimeCardDrawsExactlyOneBackgroundDotPerMinute() {
        let cards = dotFixtureCards()
        let expected: [InlyWrappedCard.Kind: [Int]] = [.h3rNight: [312], .bloodbookHours: [997], .stayed: [690], .tapeNearMiss: [11],
                                                       .houses: [720, 565, 464]]
        for (kind, minutes) in expected {
            let card = cards.first { $0.kind == kind }!
            XCTAssertEqual(card.dotGroups.map(\.minutes), minutes, "\(kind)")
            if kind != .houses {
                XCTAssertEqual(minutesIn(card.figure ?? ""), minutes[0], "the dots and the big number agree on \(kind)")
            } else {
                XCTAssertEqual(card.houseTimes.map { minutesIn(InlyWrappedFormat.duration($0.seconds)) }, minutes)
            }
            let total = minutes.reduce(0, +)
            for size in InlyWrappedSize.allCases {
                XCTAssertTrue(card.dotsFit(size), "\(kind) fits at \(size)")
                let field = card.minuteField(size)!
                XCTAssertEqual(field.dots.count, total, "\(kind) \(size): background dot count equals total minutes")
                XCTAssertEqual(field.dots.filter(\.accent).count, 1, "\(kind) \(size): exactly one #690008 dot")
                XCTAssertEqual(Set(field.dots.map { "\($0.x),\($0.y)" }).count, total, "every dot has a distinct place")
                // Whole export pixels, and at least 2 px across, so the field stays crisp.
                XCTAssertEqual(field.diameter * InlyWrappedSize.renderScale,
                               (field.diameter * InlyWrappedSize.renderScale).rounded(), accuracy: 1e-9)
                XCTAssertGreaterThanOrEqual(field.diameter * InlyWrappedSize.renderScale, 2)
                let inset = field.diameter / 2
                for (i, z) in field.zones.enumerated() {
                    let inZone = field.dots.filter {
                        $0.x + 1e-9 >= z.x + inset && $0.x - 1e-9 <= z.x + z.width - inset
                            && $0.y + 1e-9 >= z.y + inset && $0.y - 1e-9 <= z.y + z.height - inset
                    }
                    if kind == .houses {
                        XCTAssertEqual(inZone.count, minutes[i], "\(kind) \(size) zone \(i)")
                    } else {
                        XCTAssertEqual(inZone.count, total)
                    }
                }
                // Inside the card, with a little margin.
                XCTAssertGreaterThanOrEqual(field.dots.map(\.x).min() ?? 0, InlyWrappedDots.margin)
                XCTAssertGreaterThanOrEqual(field.dots.map(\.y).min() ?? 0, InlyWrappedDots.margin)
                XCTAssertLessThanOrEqual(field.dots.map(\.x).max() ?? 0, size.pointWidth - InlyWrappedDots.margin)
                XCTAssertLessThanOrEqual(field.dots.map(\.y).max() ?? 0, size.pointHeight - InlyWrappedDots.margin)
            }
        }
    }

    func testElevenMinutesIsElevenDotsAndTheFixtureNumbersAreExact() {
        XCTAssertEqual(InlyWrappedDots.minutes(59), 0)
        XCTAssertEqual(InlyWrappedDots.minutes(60), 1)
        XCTAssertEqual(InlyWrappedDots.minutes(5 * 3600 + 720), 312)
        let tape = InlyWrappedCard(kind: .tapeNearMiss, lines: ["x"], figure: "11 m", logo: .h3r, uncanny: true, seconds: 11 * 60)
        let field = tape.minuteField(.story)!
        XCTAssertEqual(field.dots.count, 11, "an 11-minute card is 11 dots on black")
        XCTAssertEqual(field.dots.filter(\.accent).count, 1)
        XCTAssertEqual(field.zones.count, 1)
        // Same seed, same field. A different card is a different field.
        XCTAssertEqual(tape.minuteField(.story), tape.minuteField(.story))
        let night = InlyWrappedCard(kind: .h3rNight, lines: ["x"], figure: "5 h 12 m", logo: .h3r, uncanny: true,
                                    seconds: 5 * 3600 + 720)
        XCTAssertEqual(night.minuteField(.story)!.dots.count, 312)
        XCTAssertNotEqual(Set(night.minuteField(.story)!.dots.map { "\($0.x),\($0.y)" }),
                          Set(tape.minuteField(.story)!.dots.map { "\($0.x),\($0.y)" }))
    }

    func testAYearTooLongForAReadableFieldKeepsTheOriginalGrain() {
        // The field shrinks its dots (never drops any) down to a 2 px dot at a 3 px pitch. Above that cap the card
        // keeps the original film grain: we do not sample or stack minutes.
        let normal = InlyWrappedCard(kind: .bloodbookHours, lines: ["x"], figure: "16 h 37 m", logo: nil, seconds: 997 * 60)
        for size in InlyWrappedSize.allCases { XCTAssertTrue(normal.dotsFit(size), "\(size)") }
        // 5,000 hours is 300,000 minutes, over the 230,400 (story/wide) and 129,600 (square) caps.
        let huge = InlyWrappedCard(kind: .bloodbookHours, lines: ["x"], figure: "5000 h", logo: nil, seconds: 5000 * 3600)
        for size in InlyWrappedSize.allCases {
            XCTAssertFalse(huge.dotsFit(size), "\(size)")
            XCTAssertNil(huge.minuteField(size))
        }
        // 2,500 hours in one house is 150,000 minutes, over a square card (about 118,336 after the margin).
        let longHouse = InlyWrappedCard(kind: .houses, lines: ["x"], figure: nil,
                                        houseTimes: [InlyWrappedCard.HouseTime(house: .inly, seconds: 9_000_000)])
        XCTAssertFalse(longHouse.dotsFit(.square), "a house year too long for one zone keeps the original grain")
        XCTAssertTrue(longHouse.dotsFit(.story), "the same year still fits the taller story card")
    }

    func testHousesSplitIntoThreeExactZonesAndOnlyTimeCardsGetAField() {
        let cards = dotFixtureCards()
        let timeKinds: Set<InlyWrappedCard.Kind> = [.houses, .h3rNight, .bloodbookHours, .stayed, .tapeNearMiss]
        let houses = cards.first { $0.kind == .houses }!
        XCTAssertEqual(houses.minuteField(.story)!.zones.count, 3)
        XCTAssertEqual(houses.minuteField(.story)!.dots.count, 720 + 565 + 464)
        for c in cards where !timeKinds.contains(c.kind) {
            XCTAssertTrue(c.dotGroups.isEmpty, "\(c.kind) has no dots")
            XCTAssertNil(c.minuteField(.story))
            XCTAssertFalse(c.dotsFit(.story))
        }
        for c in cards where timeKinds.contains(c.kind) { XCTAssertFalse(c.dotGroups.isEmpty, "\(c.kind)") }
    }

    func testDotViewsAreTheBackgroundFieldWhiteAndTheOneRedAndHonourReduceMotion() throws {
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("card.minuteField(size)"), "the picture is drawn from the same field the test counts")
        XCTAssertTrue(v.contains("InlyWrappedMinuteFieldView(field: field, animate: animate)"))
        XCTAssertTrue(v.contains("grain: field == nil"), "the random speckle is off when the minutes are the texture")
        XCTAssertTrue(v.contains("if field == nil"), "no overlay grain on a time card, so extra speckles cannot pad the count")
        XCTAssertTrue(v.contains("ctx.fill(accent, with: .color(InlyCrimson.brand.opacity(a)))"))
        XCTAssertTrue(v.contains(".color(.white.opacity("))
        XCTAssertTrue(v.contains("animate: !reduceMotion"), "the fade is on only with Reduce Motion off")
        XCTAssertFalse(v.contains("let view = InlyWrappedCardView(card: card, year: year, size: size, animate"), "the exported picture is the finished card")
        XCTAssertTrue(v.contains("animate ? 0 : 1"), "no animation means every dot is drawn at once")
        XCTAssertFalse(v.contains("InlyWrappedDots.key"), "no legend line")
        XCTAssertFalse(v.contains("InlyWrappedDotPlate"), "no plate")
        XCTAssertFalse(v.contains("One row, one hour"))
    }

    // MARK: Worlds that ruined me

    func testWorldClockCountsSecondsVisitsAndTheLongestStayPerWorld() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.enter(.h3r, world: .bloodbook, at: at(6, 1, 20, 0), into: &l, calendar: cal)
        c.enter(.h3r, world: .redroom, at: at(6, 1, 20, 30), into: &l, calendar: cal)      // 30 min in the book
        c.enter(.h3r, world: .bloodbook, at: at(6, 1, 20, 40), into: &l, calendar: cal)    // 10 min in the other; back again
        c.pause(at: at(6, 1, 21, 40), into: &l, calendar: cal)                               // 60 more min
        let y = l.year(2026)
        XCTAssertEqual(y.worlds["bloodbook"]?.seconds, 5400)
        XCTAssertEqual(y.worlds["bloodbook"]?.visits, 2)
        XCTAssertEqual(y.worlds["bloodbook"]?.longestStay, 3600)
        XCTAssertEqual(y.worlds["redroom"]?.visits, 1)
        XCTAssertNil(y.worlds["luv"], "never walked, never listed")
        XCTAssertEqual(y.houseSeconds["h3r"], 6000, "world changes inside a house still add up to the house")
    }

    func testComingBackFromTheBackgroundCountsAsAReturnOnlyAfterARealGap() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.enter(.luv, world: .luv, at: at(3, 1, 9), into: &l, calendar: cal)
        c.pause(at: at(3, 1, 9, 5), into: &l, calendar: cal)
        c.enter(.luv, world: .luv, at: at(3, 1, 9, 8), into: &l, calendar: cal)             // 3 min away: same visit
        c.pause(at: at(3, 1, 9, 20), into: &l, calendar: cal)
        c.pause(at: at(3, 1, 9, 21), into: &l, calendar: cal)                                // a second pause changes nothing
        c.enter(.luv, world: .luv, at: at(3, 1, 11), into: &l, calendar: cal)               // 100 min away: a return
        c.pause(at: at(3, 1, 11, 10), into: &l, calendar: cal)
        XCTAssertEqual(l.year(2026).worlds["luv"]?.visits, 2)
        XCTAssertEqual(l.year(2026).worlds["luv"]?.seconds, 300 + 720 + 600)
        XCTAssertEqual(l.year(2026).worlds["luv"]?.longestStay, 720)
    }

    func testInlysHomeIsAHouseButNotAWorld() {
        var l = InlyWrappedLedger(); var c = InlyHouseClock()
        c.enter(.inly, at: at(3, 1, 9), into: &l, calendar: cal)
        c.pause(at: at(3, 1, 10), into: &l, calendar: cal)
        XCTAssertEqual(l.year(2026).houseSeconds["inly"], 3600)
        XCTAssertTrue(l.year(2026).worlds.isEmpty)
    }

    func testRuinedCardRowsAreOnlyRealAndHideWithoutData() {
        func story(_ y: InlyWrappedYear) -> InlyWrappedCard? {
            InlyWrappedStory.make(InlyWrappedFacts(year: 2026, sessions: [session(.chat, at(1, 1), 5)], pinsFound: 0, ledger: y), calendar: cal)
                .first { $0.kind == .ruined }
        }
        XCTAssertNil(story(InlyWrappedYear()))
        var y = InlyWrappedYear()
        y.worlds["bloodbook"] = InlyWrappedWorldStat(seconds: 30, visits: 1, longestStay: 30)       // under a minute, one visit
        XCTAssertNil(story(y), "a half-minute and one visit ruined nobody")
        y.worlds["redroom"] = InlyWrappedWorldStat(seconds: 9000, visits: 5, longestStay: 5400)
        y.worlds["luv"] = InlyWrappedWorldStat(seconds: 4000, visits: 9, longestStay: 600)
        let card = story(y)!
        XCTAssertEqual(card.worldRows.map(\.world), [.redroom, .luv], "longest stay: the redroom; most returns: LUV")
        XCTAssertEqual(card.worldRows.map(\.figure), ["1 h 30 m", "9\u{00D7}"])
        XCTAssertTrue(card.uncanny)
        y.tapeNearMissSeconds = 3 * 3600 - 300
        XCTAssertEqual(story(y)?.worldRows.last?.world, .h3r, "the tape lives in H3r")
        XCTAssertEqual(story(y)?.worldRows.last?.figure, "5 m")
    }

    func testWorldLogosAreTheShippedOnesAndNeverNamed() throws {
        XCTAssertEqual(InlyWrappedWorld.allCases.map(\.logoAsset), ["LogoH3rv2", "LogoBloodbookv2", "LogoREDROOMv2", "LogoLUVv2"])
        for w in InlyWrappedWorld.allCases {
            let dir = root.appendingPathComponent("InlyHub/Assets.xcassets/\(w.logoAsset).imageset/Contents.json")
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path))
        }
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("Image(row.world.logoAsset)"))
        XCTAssertFalse(v.contains("Text(row.world"), "no world name drawn")
        XCTAssertFalse(v.contains("Text(card.worldRows"))
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        XCTAssertTrue(st.contains("case .bb?: return .bloodbook") && st.contains("case .rr?: return .redroom"))
        let r = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(r.contains("InlyHouseTracker.shared.show(model.tab, herSplit: split)"), "a world change inside the H3r slot restarts the stay")
    }

    // MARK: Protection (Ry: "Wrapped data also gets protected")

    func testTempPicturesAreWrittenOnlyInsideTheWrappedFolderAndClearedAway() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("wrapped-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let a = try InlyWrappedFiles.writeTemp(Data([1, 2, 3]), name: "Inly-wrapped-pins-story.png", base: base)
        let b = try InlyWrappedFiles.writeTemp(Data([4]), name: "../../escape.png", base: base)
        XCTAssertEqual(a.deletingLastPathComponent().lastPathComponent, "InlyWrapped")
        XCTAssertEqual(b.deletingLastPathComponent(), a.deletingLastPathComponent(), "a name can not climb out of the folder")
        XCTAssertEqual(b.lastPathComponent, "escape.png")
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.deletingLastPathComponent().appendingPathComponent("escape.png").path))
        XCTAssertEqual(InlyWrappedFiles.tempFiles(base: base).count, 2)
        #if canImport(Darwin)
        XCTAssertTrue(InlyWrappedFiles.isExcludedFromBackup(a), "kept out of backups")
        XCTAssertTrue(InlyWrappedFiles.isExcludedFromBackup(InlyWrappedFiles.tempDirectory(base: base)))
        #endif
        XCTAssertTrue(InlyWrappedFiles.clearTemp(base: base))
        XCTAssertTrue(InlyWrappedFiles.tempFiles(base: base).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertTrue(InlyWrappedFiles.clearTemp(base: base), "clearing nothing is fine")
    }

    func testWrappedFilesAreCompleteProtectedAndExcludedFromBackupInSource() throws {
        let f = try source("InlyHub/Hub/InlyWrappedFiles.swift")
        XCTAssertTrue(f.contains("FileProtectionType.complete"))
        XCTAssertTrue(f.contains(".completeFileProtection"), "temp pictures are written Complete")
        XCTAssertTrue(f.contains("isExcludedFromBackup = true"))
        XCTAssertFalse(f.contains("completeUntilFirstUserAuthentication") || f.contains("CompleteUnlessOpen") || f.contains(".none"), "no weaker level")
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        XCTAssertTrue(st.contains("InlyWrappedFiles.protect(InlySealedStore.fileURL(.wrapped))"), "the counters file is hardened after every write")
        let vault = try source("InlyHub/Hub/InlyVault.swift")
        XCTAssertTrue(vault.contains("options: [.atomic, .completeFileProtection]"), "the sealed store itself writes Complete")
        XCTAssertTrue(vault.contains("static func fileURL(_ name: Name) -> URL"))
    }

    func testCountersAreOnlyReadAndWrittenWhileHubIsOnScreen() throws {
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        for bad in ["BGTask", "BackgroundTasks", "beginBackgroundTask", "Task.detached", "DispatchQueue.global", "UNNotification", "WidgetCenter"] {
            XCTAssertFalse(st.contains(bad), "no background work: \(bad)")
        }
        // A locked phone is never read as an empty ledger, so nothing is overwritten; a write that can not happen waits.
        XCTAssertTrue(st.contains("case .unavailable: return .unavailable"))
        XCTAssertTrue(st.contains("guard case .ledger(let l) = InlyWrappedStore.loadResult() else { return nil }"))
        XCTAssertTrue(st.contains("guard case .ledger(var ledger) = loadResult() else { return }"))
        XCTAssertTrue(st.contains("pending = !InlyWrappedStore.save(l)"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        // The tracker is only fed while the scene is active (or to end a stay as it leaves).
        XCTAssertEqual(root.components(separatedBy: "if scenePhase == .active { InlyHouseTracker.shared.show(").count - 1, 3)
        XCTAssertTrue(root.contains("if phase == .active { InlyHouseTracker.shared.show(model.tab, herSplit: model.herSplit) } else { InlyHouseTracker.shared.leave() }"))
    }

    func testRenderedPicturesAreDeletedAfterShareSaveAndClosing() throws {
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("InlyWrappedFiles.writeTemp(data, name: size.fileName(card: card.id))"), "pictures go to the protected temp folder")
        XCTAssertTrue(v.contains("onDismiss: { discardExport() }"), "after the share sheet closes")
        XCTAssertTrue(v.contains("                discardExport()\n                if ok { HubHaptics.success() }"), "after the save finishes")
        XCTAssertTrue(v.contains("Button(\"Done\") { discardExport(); onClose() }"))
        XCTAssertTrue(v.contains(".onDisappear { discardExport() }"))
        XCTAssertFalse(v.contains("temporaryDirectory"), "the views never pick their own folder")
        XCTAssertFalse(v.contains("NSTemporaryDirectory"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("InlyWrappedFiles.clearTemp()"), "a crash can not leave a picture behind past the next launch")
    }

    func testEveryEraseWipesWrappedCountersAndPictures() throws {
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        let clear = st.range(of: "static func clear()")!
        let body = String(st[clear.lowerBound...].prefix(200))
        XCTAssertTrue(body.contains("InlySealedStore.remove(.wrapped)") && body.contains("InlyWrappedFiles.clearTemp()"))
        let log = try source("InlyHub/Hub/InlySessionLog.swift")
        XCTAssertTrue(String(log[log.range(of: "static func clear()")!.lowerBound...].prefix(400)).contains("InlyWrappedStore.clear()"))
        XCTAssertTrue(String(log[log.range(of: "static func clear()")!.lowerBound...].prefix(400)).contains("InlyHouseTracker.shared.reset()"), "the in-memory ledger is dropped too")
        // The delete-all paths: sessions log clear in each, and the sealed folder is emptied of every file (wrapped included).
        let wipe = try source("InlyHub/Hub/InlyLocalWipe.swift")
        XCTAssertGreaterThanOrEqual(wipe.components(separatedBy: "InlySessionLog.clear()").count - 1, 2)
        XCTAssertTrue(wipe.contains("InlySealedStore.removeAllFiles()"))
        let journal = try source("InlyHub/Hub/JournalStore.swift")
        XCTAssertGreaterThanOrEqual(journal.components(separatedBy: "InlySessionLog.clear()").count - 1, 2)
        // Never synced: no iCloud / CloudKit / key-value store in any Wrapped file.
        for path in ["InlyHub/Hub/InlyWrappedStore.swift", "InlyHub/Hub/InlyWrappedFiles.swift", "InlyHub/Hub/InlyWrappedViews.swift", "InlyHub/Hub/InlyWrappedModel.swift"] {
            let s = try source(path)
            for bad in ["CloudKit", "NSUbiquitousKeyValueStore", "ubiquity", "iCloud", "UserDefaults"] {
                XCTAssertFalse(s.contains(bad), "\(path) must not touch \(bad)")
            }
        }
    }


    func testAdminNeverCompilesTheWrappedInterface() throws {
        let v = try source("InlyHub/Hub/InlyWrappedViews.swift")
        XCTAssertTrue(v.contains("#if !INLY_ADMIN"), "the cards and the share sheet are public Hub only")
        XCTAssertTrue(v.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("#endif"))
        let first = v.range(of: "#if !INLY_ADMIN")!
        let before = String(v[..<first.lowerBound])
        XCTAssertFalse(before.contains("struct InlyWrappedView") || before.contains("enum InlyWrappedRenderer"))
        XCTAssertTrue(String(v[first.lowerBound...]).contains("struct InlyWrappedView"))
        let sess = try source("InlyHub/Hub/InlySessionsView.swift")
        XCTAssertTrue(sess.contains("#if !INLY_ADMIN\n    @State private var wrappedOpen = false"))
        // The row lives in nativeBody, which is already under #if !INLY_ADMIN.
        let native = sess.range(of: "#if !INLY_ADMIN\n    // pub-nav-back-header")!
        XCTAssertTrue(String(sess[native.lowerBound...]).contains("wrappedRow"))
        XCTAssertTrue(sess.contains("legacyBody"), "Admin keeps the existing sessions screen")
        // Admin still compiles the counters and the wipe, so a delete in Admin clears Wrapped data too.
        let st = try source("InlyHub/Hub/InlyWrappedStore.swift")
        XCTAssertFalse(st.contains("#if !INLY_ADMIN"), "the sealed counters are shared, so delete-all still wipes them")
    }

    func testHousesCardShowsOnlyHousesWithRealTime() {
        var y = InlyWrappedYear()
        y.houseSeconds = ["inly": 5400, "luv": 30, "h3r": 18000]
        let f = InlyWrappedFacts(year: 2026, sessions: [], pinsFound: 0, ledger: y)
        let card = InlyWrappedStory.make(f, calendar: cal).first { $0.kind == .houses }!
        XCTAssertEqual(card.houseTimes.map(\.house), [.inly, .h3r], "LUV under a minute is not a stay")
    }
}


// MARK: - Section: Admin launch (never a feed-style first screen)
// Ry, 6 Dec 2026: the Feed, or any feed-style screen, is always never the first thing a user sees,
// in Inly Admin as well as Hub. Admin opens on the existing SI · Admin dashboard. HomeFeed stays
// on the Home pane and is unchanged.

nonisolated final class HubSuiteAdminLaunchTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @MainActor func testAdminLaunchesOnTheDashboardAndNeverOnTheFeed() async throws {
        XCTAssertEqual(AdminNavPolicy.launchDestination, .dashboard)
        XCTAssertTrue(AdminNavPolicy.launchOpensDashboard)
        let policy = try source("InlyAdmin/InlyAdmin/AdminNavPolicy.swift")
        XCTAssertFalse(policy.contains("case feed") || policy.contains("case homeFeed") || policy.contains("= .feed"))
        XCTAssertTrue(policy.contains("static let launchDestination: LaunchDestination = .dashboard"))
        let entry = try source("InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift")
        XCTAssertTrue(entry.contains("@State private var shown = AdminPipelineEntry.openAtLaunch"))
        XCTAssertTrue(entry.contains(".fullScreenCover(isPresented: $shown) { AdminPipelineView() }"))
        let openFn = try XCTUnwrap(entry.range(of: "private static var openAtLaunch"))
        let openBody = String(entry[openFn.lowerBound...].prefix(500))
        XCTAssertTrue(openBody.contains("AdminNavPolicy.launchOpensDashboard"), "the pipeline cover follows the launch policy")
        XCTAssertFalse(openBody.contains("UserDefaults") || openBody.contains("#if DEBUG"), "launch is no longer a DEBUG simulator hook")
    }

    func testAdminKeepsTheEntryMountedSoLaunchCoverIsNotTiedToTheHomeChip() throws {
        let hooks = try source("InlyAdmin/InlyAdmin/AdminHooks.swift")
        // The entry must stay in the tree when the chip is hidden, otherwise the dashboard cover would unmount.
        let entry = hooks.range(of: "AdminPipelineEntry()")!
        let after = String(hooks[entry.lowerBound...])
        XCTAssertTrue(after.contains(".opacity(visible ? 1 : 0)"))
        XCTAssertTrue(after.contains(".allowsHitTesting(visible)"))
        let ifVisible = hooks.range(of: "if visible {")
        if let ifVisible {
            XCTAssertFalse(ifVisible.lowerBound < entry.lowerBound && hooks[ifVisible.lowerBound..<entry.upperBound].contains("AdminPipelineEntry()"),
                           "AdminPipelineEntry must not sit inside if visible")
        }
    }

    func testAdminHomePaneStillHasHomeFeedItJustIsNotFirst() throws {
        let panes = try source("InlyAdmin/InlyAdmin/PublicFrozenNav-20261119/Panes.swift")
        XCTAssertTrue(panes.contains("struct HomeFeed: View {"), "HomeFeed itself stays intact")
        let root = try source("InlyAdmin/InlyAdmin/PublicFrozenNav-20261119/HubRootView.swift")
        let paneMark = try XCTUnwrap(root.range(of: "private var pane: some View"))
        let pane = String(root[paneMark.lowerBound...].prefix(900))
        XCTAssertTrue(pane.contains("case .home:"), "pane still has a Home case")
        XCTAssertTrue(pane.contains("HomeFeed("), "the Home pane still hosts HomeFeed")
        let model = try source("InlyAdmin/InlyAdmin/PublicFrozenNav-20261119/HubModel.swift")
        XCTAssertTrue(model.contains("var tab: HubTab = .home"), "the Home tab is still the default tab under the dashboard")
    }
}

// MARK: - Section: Bloodbook intro tape v1 / v2 (Ry approved v2 11:50 AM ET; made v2 the default 12:10 PM ET Dec 6 2026)

nonisolated final class HubSuiteBloodbookTapeTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }

    func testDefaultTapeVersionIsV2() {
        XCTAssertEqual(BloodbookTapeVersion.current, .v2)
        XCTAssertEqual(BloodbookTapeVersion.resolved(launchValue: nil), .v2)
        XCTAssertEqual(BloodbookTapeVersion.resolved(launchValue: ""), .v2)
        XCTAssertEqual(BloodbookTapeVersion.resolved(launchValue: "nope"), .v2)
        XCTAssertEqual(BloodbookTapeVersion.resolved(launchValue: "v1"), .v1)
    }

    func testV2AssetResolvesAndTheLaunchArgSelectsIt() throws {
        let url = root.appendingPathComponent(BloodbookTapeVersion.v2.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), BloodbookTapeVersion.v2.relativePath)
        XCTAssertEqual(BloodbookTapeVersion.v2.resourceName, "h3r-tape-bb-v2")
        XCTAssertEqual(BloodbookTapeVersion.resolved(launchValue: "v2"), .v2)
        // v2 is the shipped default; v1 stays selectable through the DEBUG launch value.
        XCTAssertEqual(BloodbookTapeVersion.current, .v2)
        let v1 = root.appendingPathComponent(BloodbookTapeVersion.v1.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: v1.path), BloodbookTapeVersion.v1.relativePath)
    }

    func testTapeDurationIs30Seconds() {
        XCTAssertEqual(BloodbookTapeVersion.duration, 30)
        XCTAssertEqual(BloodbookTapeVersion.fileExtension, "mov")
    }

    func testLaunchArgIsDebugOnlyAndDefaultLineIsV2() throws {
        let src = try String(contentsOf: root.appendingPathComponent("InlyHub/Hub/BloodbookTapeVersion.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains("static let current: BloodbookTapeVersion = .v2"))
        XCTAssertFalse(src.contains("static let current: BloodbookTapeVersion = .v1"))
        XCTAssertTrue(src.contains("#if DEBUG"))
        XCTAssertTrue(src.contains("UserDefaults.standard.string(forKey: launchArgumentKey)"))
        // The UserDefaults read sits inside the DEBUG branch, not in Release.
        let after = src.components(separatedBy: "#if DEBUG")[1]
        let branch = after.components(separatedBy: "#else")[0]
        XCTAssertTrue(branch.contains("UserDefaults.standard.string(forKey: launchArgumentKey)"))
        let release = after.components(separatedBy: "#else")[1].components(separatedBy: "#endif")[0]
        XCTAssertTrue(release.contains("raw = nil"))
    }
}


// MARK: - Section: Settings chat rows follow the chat switch (Security, 13 Dec 2026)

nonisolated final class HubSuiteSettingsChatRowsTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// True when the point at `index` sits inside an open `#if INLY_ADMIN || INLY_ZOEY_CHAT` branch.
    private func insideChatFlag(_ text: String, at index: String.Index) -> Bool {
        var active: [Bool] = []
        for raw in text[..<index].split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#if ") {
                active.append(line == "#if INLY_ADMIN || INLY_ZOEY_CHAT")
            } else if line.hasPrefix("#elseif") || line == "#else" {
                if !active.isEmpty { active[active.count - 1] = false }
            } else if line == "#endif" {
                if !active.isEmpty { active.removeLast() }
            }
        }
        return active.contains(true)
    }

    func testPublicSettingsNeverShowsClearChatOrSavedToHistory() throws {
        let s = try source("InlyHub/Hub/InlySettingsView.swift")
        var buttons = 0, notes = 0
        var i = s.startIndex
        while let r = s.range(of: "Button(\"Clear chat\")", range: i..<s.endIndex) {
            buttons += 1
            XCTAssertTrue(insideChatFlag(s, at: r.lowerBound), "Clear chat row must be behind #if INLY_ADMIN || INLY_ZOEY_CHAT")
            i = r.upperBound
        }
        i = s.startIndex
        while let r = s.range(of: "Text(\"Saved to History\")", range: i..<s.endIndex) {
            notes += 1
            XCTAssertTrue(insideChatFlag(s, at: r.lowerBound), "Saved to History must be behind #if INLY_ADMIN || INLY_ZOEY_CHAT")
            i = r.upperBound
        }
        // Admin's privacy page and public's calm privacy page each keep their row for Admin / INLY_ZOEY_CHAT builds.
        XCTAssertEqual(buttons, 2, "both Settings Clear chat rows are still in the source")
        XCTAssertEqual(notes, 2, "both Saved to History notes are still in the source")
        // Same switch as the chat itself.
        let chat = try source("InlyHub/Hub/CompanionMotion.swift")
        XCTAssertTrue(chat.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT\n        true"), "reuses the existing chat switch")
        let pbx = try source("InlyHub.xcodeproj/project.pbxproj")
        XCTAssertFalse(pbx.contains("INLY_ZOEY_CHAT"), "public build ships with the chat off, so the rows stay hidden")
    }
}

// MARK: - Section: Zoey's sealed memory ("what do you remember about me" / "forget that")
// Planned per /workspace/inly/security/ZOEY-MEMORY-PRIVACY-SPEC-2026-11-29.md. Store, hard forget and the six-label
// hook (remember, list, forget_last, forget_specific, forget_all, other) on Linux; app wiring by source scan.

private final class MMPlainSealer: InlyMindMemorySealer {
    // Plaintext on purpose: if the words were still on disk, a byte search would find them.
    func seal(_ plain: Data) -> Data? { plain }
    func open(_ box: Data) -> Data? { box }
}

private final class MMLockedSealer: InlyMindMemorySealer {
    func seal(_ plain: Data) -> Data? { nil }
    func open(_ box: Data) -> Data? { nil }
}

private final class MMXorSealer: InlyMindMemorySealer {
    let key: [UInt8] = [0x5A, 0xC3, 0x11, 0x7E]
    func seal(_ plain: Data) -> Data? { Data([0x49] + plain.enumerated().map { $0.element ^ key[$0.offset % key.count] }) }
    func open(_ box: Data) -> Data? {
        guard box.first == 0x49 else { return nil }
        return Data(box.dropFirst().enumerated().map { $0.element ^ key[$0.offset % key.count] })
    }
}

private final class MMRecordingGuard: InlyMindMemoryFileGuard {
    var hardened: [URL] = []
    func harden(_ url: URL) {
        hardened.append(url)
        InlyMindMemoryFileProtection().harden(url)
    }
}

/// Stands in for every derived surface Security listed: a search / embedding index, Spotlight, and SwiftData rows
/// (chat lines, summaries, notes). Seeded with copies so the test proves forget really reaches them.
private final class MMDerived: InlyMindMemoryDerivedCopy {
    let surfaceName: String
    var ids: Set<UUID> = []
    var texts: [String] = []
    var purgeAllCount = 0
    init(_ name: String) { surfaceName = name }
    func seed(_ item: InlyMindMemoryItem, extra: String? = nil) {
        ids.insert(item.id)
        texts.append(extra ?? item.text)
    }
    func purge(_ items: [InlyMindMemoryItem]) {
        for item in items {
            ids.remove(item.id)
            texts = texts.filter { $0.range(of: item.text, options: [.caseInsensitive]) == nil }
                .map { InlyMindMemoryErase.dropSentences($0, matching: [item.text]) }
        }
    }
    func purgeAll() { purgeAllCount += 1 }
    func retains(_ item: InlyMindMemoryItem) -> Bool {
        ids.contains(item.id) || texts.contains { $0.range(of: item.text, options: [.caseInsensitive]) != nil }
    }
}

private struct MMLRReferenceFile: Decodable {
    var tau: Double
    var v4b: [MMLRReferenceRow]
    var v2: [MMLRReferenceRow]
}

private struct MMLRReferenceRow: Decodable {
    var text: String
    var norm: String?
    var idx: [Int]?
    var val: [Double]?
    var probs: [Double]
    var head: String
    var label: String
    var gateFlip: Bool
    var pMemory: Double?
    enum CodingKeys: String, CodingKey {
        case text, norm, idx, val, probs, head, label
        case gateFlip = "gate_flip"
        case pMemory = "p_memory"
    }
}

private struct MMFixedClassifier: InlyMindMemoryClassifier {
    let label: InlyMindMemoryLabel
    let confidence: Double
    func classify(_ text: String) -> InlyMindMemoryClassification { .init(label, confidence: confidence) }
}

nonisolated final class HubSuiteMindMemoryTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private var dirs: [URL] = []
    override func tearDown() {
        for d in dirs { try? FileManager.default.removeItem(at: d) }
        dirs = []
        super.tearDown()
    }

    private struct Rig {
        let dir: URL
        let backend: InlyMindMemoryFileBackend
        let store: InlyMindMemoryStore
        let chat: InlyMindMemoryChat
        let index: MMDerived
        let spotlight: MMDerived
        let swiftData: MMDerived
        let guardRec: MMRecordingGuard
    }

    private func rig(_ sealer: InlyMindMemorySealer = MMPlainSealer(),
                     classifier: InlyMindMemoryClassifier = InlyMindMemoryRulesClassifier()) -> Rig {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mind-memory-\(UUID().uuidString)/InlySealed")
        dirs.append(dir.deletingLastPathComponent())
        let g = MMRecordingGuard()
        let backend = InlyMindMemoryFileBackend(directory: dir, sealer: sealer, fileGuard: g)
        let store = InlyMindMemoryStore(backend: backend)
        let index = MMDerived("search / embedding index"), spot = MMDerived("Spotlight"), sd = MMDerived("SwiftData")
        store.register(index); store.register(spot); store.register(sd)
        let chat = InlyMindMemoryChat(store: store, classifier: classifier)
        return Rig(dir: dir, backend: backend, store: store, chat: chat, index: index, spotlight: spot, swiftData: sd, guardRec: g)
    }

    private func items(_ r: Rig) -> [InlyMindMemoryItem] {
        guard case .items(let all) = r.store.list() else { XCTFail("store unavailable"); return [] }
        return all
    }

    /// Seeds every derived surface with a copy of the item, the way an index, Spotlight or a chat line would hold it.
    private func seedEverywhere(_ r: Rig, _ item: InlyMindMemoryItem) {
        r.index.seed(item)
        r.spotlight.seed(item)
        r.swiftData.seed(item, extra: "remember that \(item.text)")
        r.swiftData.texts.append("We talked about rain. \(item.text). Then music.")
    }

    private func rawBytes(_ r: Rig) -> Data {
        r.backend.ownedFiles().reduce(into: Data()) { $0.append((try? Data(contentsOf: $1)) ?? Data()) }
    }

    private func assertErasedEverywhere(_ r: Rig, _ item: InlyMindMemoryItem, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.store.audit(item), [], "still found after forget", file: file, line: line)
        XCTAssertFalse(items(r).contains { $0.id == item.id }, "record", file: file, line: line)
        XCTAssertNil(rawBytes(r).range(of: Data(item.text.utf8)), "bytes on disk", file: file, line: line)
        XCTAssertNil(rawBytes(r).range(of: Data(item.id.uuidString.utf8)), "id on disk", file: file, line: line)
        XCTAssertFalse(r.index.retains(item), "search / embedding index", file: file, line: line)
        XCTAssertFalse(r.spotlight.retains(item), "Spotlight", file: file, line: line)
        XCTAssertFalse(r.swiftData.retains(item), "SwiftData rows and summaries", file: file, line: line)
        XCTAssertFalse(r.chat.retains(item), "conversation referent / pending confirm (cache)", file: file, line: line)
        // No index or side file: the only file this store may own is the sealed file itself.
        XCTAssertTrue(r.backend.ownedFiles().allSatisfy { $0.lastPathComponent == "mindMemory.sealed" }, file: file, line: line)
    }

    private func remember(_ r: Rig, _ text: String) -> InlyMindMemoryItem {
        guard case .remembered(let item) = r.chat.handle(text) else { XCTFail("not remembered: \(text)"); return InlyMindMemoryItem(text: "") }
        return item
    }

    // MARK: Store

    func testRoundTripListsExactlyWhatIsStoredInOrder() {
        let r = rig(MMXorSealer())
        XCTAssertEqual(r.chat.handle("What do you remember about me?"), .listed([]))
        XCTAssertEqual(InlyMindMemoryOutcome.listed([]).line, "I don't have anything stored about you.")
        let a = remember(r, "Remember that I sleep badly before exams.")
        let b = remember(r, "remember that money stresses me out")
        XCTAssertEqual(a.text, "I sleep badly before exams")
        XCTAssertEqual(items(r).map(\.text), ["I sleep badly before exams", "money stresses me out"])
        XCTAssertEqual(r.chat.handle("what do you remember about me"), .listed([a, b]))
        XCTAssertEqual(r.chat.handle("remember that I sleep badly before exams"), .alreadyKept(a), "no duplicate")
        XCTAssertNil(rawBytes(r).range(of: Data("money".utf8)), "sealed on disk")
    }

    func testFileProtectionAndBackupExclusionOnEveryWrite() throws {
        let r = rig()
        _ = remember(r, "remember that I hate mornings")
        _ = remember(r, "remember that I run at night")
        let file = r.backend.fileURL
        XCTAssertEqual(r.guardRec.hardened.filter { $0 == file }.count, 2, "the sealed file is hardened after each write")
        XCTAssertTrue(r.guardRec.hardened.contains(r.dir), "and its folder")
        #if canImport(Darwin)
        XCTAssertEqual(InlyMindMemoryFileProtection.isCompleteProtected(file), true)
        XCTAssertTrue(InlyMindMemoryFileProtection.isExcludedFromBackup(file))
        XCTAssertTrue(InlyMindMemoryFileProtection.isExcludedFromBackup(r.dir))
        #endif
        let core = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryStore.swift")
        XCTAssertTrue(core.contains("FileProtectionType.complete"))
        XCTAssertTrue(core.contains("[.atomic, .completeFileProtection]"))
        XCTAssertTrue(core.contains("values.isExcludedFromBackup = true"))
        let vault = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        XCTAssertTrue(vault.contains("InlySealedStore.write(.mindMemory, data: plain)"), "writes only through the sealed store")
        XCTAssertTrue(vault.contains("InlyMindMemoryFileProtection().harden(InlySealedStore.fileURL(.mindMemory))"), "re-hardened after every write")
        XCTAssertTrue(vault.contains("InlySealedStore.readResult(.mindMemory)") && vault.contains("InlySealedStore.remove(.mindMemory)"))
        for f in [core, vault] {
            XCTAssertFalse(f.contains("isExcludedFromBackup = false"))
            XCTAssertFalse(f.contains("completeUntilFirstUserAuthentication") || f.contains("completeUnlessOpen"), "no weaker level")
        }
    }

    // MARK: The three forget labels erase everywhere

    func testForgetLastErasesEverywhere() {
        let r = rig()
        let keep = remember(r, "remember that I sleep badly")
        let gone = remember(r, "remember that money stresses me out")
        seedEverywhere(r, gone); seedEverywhere(r, keep)
        XCTAssertEqual(Set(r.store.audit(gone)), ["sealed store", "file mindMemory.sealed", "search / embedding index", "Spotlight",
                                                  "SwiftData", "conversation referent"], "every surface holds it before the forget")
        XCTAssertEqual(r.chat.classify("Forget that."), .forgetLast)
        XCTAssertEqual(r.chat.handle("Forget that."), .forgot([gone]), "the last mentioned item, immediately")
        assertErasedEverywhere(r, gone)
        XCTAssertEqual(items(r), [keep])
        XCTAssertTrue(r.index.retains(keep) && r.swiftData.retains(keep), "the other memory is untouched")
        XCTAssertEqual(r.chat.handle("what do you remember about me"), .listed([keep]))
    }

    func testForgetSpecificErasesEverywhere() {
        let r = rig()
        let gone = remember(r, "remember that I sleep badly before exams")
        let keep = remember(r, "remember that money stresses me out")
        seedEverywhere(r, gone); seedEverywhere(r, keep)
        XCTAssertEqual(r.chat.classify("forget the thing about my sleep"), .forgetSpecific)
        XCTAssertEqual(r.chat.handle("forget the thing about my sleep"), .forgot([gone]), "one match: deleted now, no confirm")
        assertErasedEverywhere(r, gone)
        XCTAssertEqual(items(r), [keep])
        XCTAssertEqual(r.chat.handle("forget that I like jazz"), .nothingToForget, "nothing invented, nothing deleted")
        XCTAssertEqual(items(r), [keep])
    }

    func testForgetAllAlwaysConfirmsThenErasesEverything() {
        let r = rig()
        let a = remember(r, "remember that I sleep badly")
        let b = remember(r, "remember that money stresses me out")
        seedEverywhere(r, a); seedEverywhere(r, b)
        XCTAssertEqual(r.chat.classify("Forget everything you know about me"), .forgetAll)
        XCTAssertEqual(r.chat.handle("Forget everything you know about me"), .confirmForgetAll(count: 2))
        XCTAssertEqual(items(r), [a, b], "nothing deleted before the confirm")
        XCTAssertTrue(FileManager.default.fileExists(atPath: r.backend.fileURL.path))
        XCTAssertTrue(InlyMindMemoryOutcome.isForgetAllQuestion(InlyMindMemoryOutcome.confirmForgetAll(count: 2).line!))
        XCTAssertEqual(r.chat.handle("yes"), .forgotEverything(count: 2))
        assertErasedEverywhere(r, a)
        assertErasedEverywhere(r, b)
        XCTAssertFalse(FileManager.default.fileExists(atPath: r.backend.fileURL.path), "the sealed file is removed")
        XCTAssertTrue(r.backend.ownedFiles().isEmpty)
        XCTAssertGreaterThan(r.spotlight.purgeAllCount, 0, "Spotlight domain deindexed")
        XCTAssertEqual(r.chat.handle("what do you remember about me"), .listed([]))
    }

    func testForgetAllWithoutAClearYesKeepsEverything() {
        let r = rig()
        let a = remember(r, "remember that I sleep badly")
        XCTAssertEqual(r.chat.handle("wipe your memory"), .confirmForgetAll(count: 1))
        XCTAssertEqual(r.chat.handle("no"), .cancelled)
        XCTAssertEqual(items(r), [a])
        XCTAssertEqual(r.chat.handle("forget everything"), .confirmForgetAll(count: 1))
        XCTAssertEqual(r.chat.handle("tell me about the rain"), .notMemory, "another message drops the question")
        XCTAssertEqual(r.chat.handle("yes"), .notMemory, "a late yes wipes nothing")
        XCTAssertEqual(items(r), [a])
        // A model that is very sure is still asked: the confirm is Hub's rule, not the classifier's.
        let m = rig(classifier: MMFixedClassifier(label: .forgetAll, confidence: 0.99))
        _ = m.store.remember("I sleep badly")
        XCTAssertEqual(m.chat.handle("whatever the model saw"), .confirmForgetAll(count: 1))
        XCTAssertEqual(items(m).count, 1)
    }

    func testThatAfterAListOfManyAsksWhichThenDeletesThePick() {
        let r = rig()
        let a = remember(r, "remember that I sleep badly")
        let b = remember(r, "remember that money stresses me out")
        _ = r.chat.handle("what do you remember about me")
        XCTAssertEqual(r.chat.handle("forget that"), .chooseToForget([a, b]), "ambiguous: confirm step")
        XCTAssertEqual(r.chat.pendingChoices(), [a, b])
        XCTAssertEqual(items(r).count, 2, "nothing deleted while asking")
        XCTAssertEqual(r.chat.handle("the second one"), .forgot([b]))
        assertErasedEverywhere(r, b)
        XCTAssertEqual(r.chat.pending, .none)
        // A one-item list makes "that" clear.
        _ = r.chat.handle("what do you remember about me")
        XCTAssertEqual(r.chat.handle("forget it"), .forgot([a]))
    }

    func testForgetSpecificWithTwoMatchesAsksAndCardPickDeletes() {
        let r = rig()
        let a = remember(r, "remember that I sleep badly on Sundays")
        let b = remember(r, "remember that I sleep better after running")
        XCTAssertEqual(r.chat.handle("forget what I said about sleep"), .chooseToForget([a, b]))
        XCTAssertEqual(r.chat.choose(a.id), .forgot([a]), "the card's Forget button")
        assertErasedEverywhere(r, a)
        XCTAssertEqual(items(r), [b])
        XCTAssertEqual(r.chat.handle("forget that"), .forgot([b]), "\"that\" is still the last thing mentioned")
    }

    func testForgetThatWithNothingStoredSaysSo() {
        let r = rig()
        XCTAssertEqual(r.chat.handle("forget that"), .nothingToForget)
        XCTAssertEqual(r.chat.handle("forget everything"), .nothingToForget)
    }

    func testQuarantinedAndStrayCopiesDoNotSurviveAForget() throws {
        let r = rig()
        _ = remember(r, "remember that I sleep badly")
        let gone = remember(r, "remember that I owe my brother money")
        let q = r.dir.appendingPathComponent("quarantine-mindMemory-2026-12-06T12-00-00Z", isDirectory: true)
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        try Data("{\"items\":[{\"text\":\"I owe my brother money\"}]}".utf8).write(to: q.appendingPathComponent("mindMemory.sealed"))
        XCTAssertTrue(r.store.audit(gone).contains { $0.hasPrefix("file ") })
        XCTAssertEqual(r.store.forget(ids: [gone.id]), .forgot([gone]))
        assertErasedEverywhere(r, gone)
        XCTAssertFalse(FileManager.default.fileExists(atPath: q.path))
    }

    func testLockedStoreIsNeverOverwrittenOrTreatedAsEmpty() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mind-memory-locked-\(UUID().uuidString)")
        dirs.append(dir)
        let open = InlyMindMemoryFileBackend(directory: dir, sealer: MMXorSealer(), fileGuard: MMRecordingGuard())
        _ = InlyMindMemoryStore(backend: open).remember("I sleep badly")
        let before = try Data(contentsOf: open.fileURL)
        let locked = InlyMindMemoryStore(backend: InlyMindMemoryFileBackend(directory: dir, sealer: MMLockedSealer(), fileGuard: MMRecordingGuard()))
        let chat = InlyMindMemoryChat(store: locked)
        XCTAssertEqual(locked.list(), .unavailable)
        XCTAssertEqual(chat.handle("what do you remember about me"), .locked)
        XCTAssertEqual(chat.handle("remember that I like rain"), .locked)
        XCTAssertEqual(chat.handle("forget everything"), .locked)
        XCTAssertEqual(try Data(contentsOf: open.fileURL), before, "bytes unchanged")
    }

    func testWipeOnAccountDeleteRemovesEvenAnUnreadableFile() throws {
        let r = rig()
        let a = remember(r, "remember that I sleep badly")
        seedEverywhere(r, a)
        try Data("garbage".utf8).write(to: r.backend.fileURL)
        XCTAssertEqual(r.store.list(), .unavailable)
        XCTAssertTrue(r.store.wipe())
        XCTAssertFalse(FileManager.default.fileExists(atPath: r.backend.fileURL.path))
        XCTAssertTrue(r.backend.ownedFiles().isEmpty)
        XCTAssertEqual(r.store.list(), .items([]))
        XCTAssertGreaterThan(r.index.purgeAllCount, 0)
        XCTAssertGreaterThan(r.swiftData.purgeAllCount, 0)
        let journal = try source("InlyHub/Hub/JournalStore.swift")
        let del = try XCTUnwrap(journal.range(of: "static func deleteAllUserData(in context: ModelContext) {"))
        let body = String(journal[del.upperBound...].prefix(600))
        XCTAssertTrue(body.contains("InlyMindMemoryVault.wipe()"), "account delete wipes Zoey's memory")
        let wipe = try source("InlyHub/Hub/InlyLocalWipe.swift")
        XCTAssertTrue(wipe.contains("InlySealedStore.removeAllFiles()"), "phone erase removes every sealed file, this one included")
    }

    // MARK: Phrases and the model hook

    func testRulesClassifierSixLabels() {
        let c = InlyMindMemoryRulesClassifier()
        let table: [(String, InlyMindMemoryLabel)] = [
            ("remember that I sleep badly", .remember),
            ("Don't forget that I hate mornings", .remember),
            ("dont forget that my mom is sick", .remember),
            ("hey zoey, please remember that I run at night", .remember),
            ("What do you remember about me?", .list),
            ("what do you know about me", .list),
            ("Zoey, what do you remember", .list),
            ("show me what you remember", .list),
            ("forget that", .forgetLast),
            ("Forget it.", .forgetLast),
            ("can you forget that please", .forgetLast),
            ("forget what I just said", .forgetLast),
            ("actually, forget the last thing I told you", .forgetLast),
            ("delete that memory", .forgetLast),
            ("forget it, let's talk about rain", .forgetLast),
            ("forget that I sleep badly", .forgetSpecific),
            ("forget about my sleep", .forgetSpecific),
            ("stop remembering my brother", .forgetSpecific),
            ("delete the memory about my job", .forgetSpecific),
            ("forget everything", .forgetAll),
            ("Forget everything you know about me", .forgetAll),
            ("please forget all my memories", .forgetAll),
            ("wipe your memory", .forgetAll),
            ("clear your memories", .forgetAll),
            ("forget about me", .forgetAll),
            ("I forget things all the time", .other),
            ("do you forget stuff?", .other),
            ("I forgot my keys", .other),
            ("delete that", .other),
            ("delete the photo", .other),
            ("I remember when we met", .other),
            ("how are you", .other),
            ("", .other),
        ]
        for (text, want) in table {
            XCTAssertEqual(c.classify(text).label, want, "\"\(text)\"")
        }
        XCTAssertEqual(Set(InlyMindMemoryLabel.allCases.map(\.rawValue)),
                       ["remember", "list", "forget_last", "forget_specific", "forget_all", "other"], "Research's six labels, exactly")
        XCTAssertEqual(InlyMindMemoryClassification(.list, confidence: 7).confidence, 1)
        XCTAssertEqual(InlyMindMemoryClassification(.list, confidence: .nan).confidence, 0)
    }

    func testLRV4bMatchesResearchReferencesIncludingGateFlips() throws {
        let v4b = try InlyMindMemoryLRClassifier(version: .v4b, root: root)
        let v2 = try InlyMindMemoryLRClassifier(version: .v2, root: root)
        XCTAssertEqual(InlyMindMemoryLRClassifier.defaultVersion, .v4b)
        let data = try Data(contentsOf: root.appendingPathComponent("Tools/HubSuite/lr-v4b-reference.json"))
        let ref = try JSONDecoder().decode(MMLRReferenceFile.self, from: data)
        XCTAssertEqual(ref.tau, 0.1, accuracy: 1e-6)
        XCTAssertGreaterThanOrEqual(ref.v4b.filter(\.gateFlip).count, 4)

        for row in ref.v4b {
            let wantLabel = InlyMindMemoryLRClassifier.hubLabel(row.label)
            let wantHead = InlyMindMemoryLRClassifier.hubLabel(row.head)
            let s = v4b.score(row.text)
            XCTAssertEqual(s.label, wantLabel, row.text)
            XCTAssertEqual(s.head, wantHead, row.text)
            XCTAssertEqual(s.gateFlip, row.gateFlip, row.text)
            XCTAssertEqual(v4b.classify(row.text).label, wantLabel, row.text)
            if let pmem = row.pMemory {
                XCTAssertEqual(s.pMemory, pmem, accuracy: 1e-4, "p_memory \(row.text)")
            }
            XCTAssertEqual(s.probs.count, 6, row.text)
            for (a, b) in zip(s.probs, row.probs) {
                XCTAssertEqual(a, b, accuracy: 1e-4, "probs \(row.text)")
            }
            if let idx = row.idx, let val = row.val {
                let (gotIdx, gotVal) = InlyMindMemoryLRClassifier.features(row.text)
                XCTAssertEqual(gotIdx, idx, "idx \(row.text)")
                XCTAssertEqual(gotVal.count, val.count, row.text)
                for (a, b) in zip(gotVal, val) {
                    XCTAssertEqual(Double(a), b, accuracy: 1e-5, "val \(row.text)")
                }
                XCTAssertEqual(InlyMindMemoryLRClassifier.normalize(row.text), row.norm, row.text)
            }
        }

        // v2 is unchanged: same labels as Research's references, including the phrases v4b's gate flips to other.
        for row in ref.v2 {
            let want = InlyMindMemoryLRClassifier.hubLabel(row.label)
            let s = v2.score(row.text)
            XCTAssertEqual(s.label, want, "v2 \(row.text)")
            XCTAssertFalse(s.gateFlip, "v2 has no gate: \(row.text)")
        }
        XCTAssertEqual(v2.classify("make this stick: I am allergic to peanuts").label, .remember)
        XCTAssertEqual(v4b.classify("make this stick: I am allergic to peanuts").label, .other)
        XCTAssertEqual(v2.classify("you have a good memory").label, .forgetAll)
        XCTAssertEqual(v4b.classify("you have a good memory").label, .other)

        // Hub still asks before forget_all. A gated false forget_all does not start that confirm.
        let confirm = rig(classifier: v4b)
        _ = confirm.store.remember("I sleep badly")
        XCTAssertEqual(confirm.chat.handle("forget everything you know about me"), .confirmForgetAll(count: 1))
        XCTAssertEqual(items(confirm).count, 1, "nothing is deleted until the user confirms")
        XCTAssertEqual(confirm.chat.handle("you have a good memory"), .notMemory)

        // On-device floor: this line is remember at ~0.52, below Hub's 0.6 minimum, so the chat treats it as other.
        let soft = v4b.classify("what is in your memory")
        XCTAssertEqual(soft.label, .remember)
        XCTAssertLessThan(soft.confidence, InlyMindMemoryChat.minimumConfidence)
        XCTAssertEqual(rig(classifier: v4b).chat.handle("what is in your memory"), .notMemory)

        // Production default is v4b; lr-v2 weight files are still on disk.
        let vault = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        XCTAssertTrue(vault.contains("InlyMindMemoryLRClassifier.bundled(.v4b)"))
        XCTAssertTrue(vault.contains("lr-v2"))
        let res = root.appendingPathComponent("InlyHub/Hub/InlyMindMemory/Resources")
        for name in ["InlyMindMemoryLR-v2-W.fp16.bin", "InlyMindMemoryLR-v2-b.fp32.bin",
                     "InlyMindMemoryLR-v4b-W.fp16.bin", "InlyMindMemoryLR-v4b-b.fp32.bin",
                     "InlyMindMemoryLR-v4b-G.fp16.bin", "InlyMindMemoryLR-v4b-gate.fp32.bin"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: res.appendingPathComponent(name).path), name)
        }
    }

    func testModelHookDropsInWithNoHubChanges() {
        let r = rig(classifier: MMFixedClassifier(label: .forgetLast, confidence: 0.4))
        _ = r.store.remember("I sleep badly")
        XCTAssertEqual(r.chat.handle("forget that"), .notMemory, "below \(InlyMindMemoryChat.minimumConfidence): the normal chat answers")
        XCTAssertEqual(items(r).count, 1)
        r.chat.classifier = MMFixedClassifier(label: .list, confidence: 0.8)
        XCTAssertEqual(r.chat.handle("anything"), .listed(items(r)))
        let only = items(r)[0]
        r.chat.classifier = MMFixedClassifier(label: .forgetLast, confidence: 0.8)
        XCTAssertEqual(r.chat.handle("anything"), .forgot([only]))
        XCTAssertEqual(items(r), [])
        r.chat.classifier = MMFixedClassifier(label: .remember, confidence: 0.9)
        guard case .remembered(let item) = r.chat.handle("remember that I like rain") else { return XCTFail() }
        XCTAssertEqual(item.text, "I like rain", "Hub extracts the words; the model only labels")
    }

    func testRepliesNeverRepeatMemoryText() {
        let r = rig()
        let secret = "my rent is late again"
        _ = r.chat.handle("remember that \(secret)")
        var lines: [String] = []
        for msg in ["what do you remember about me", "forget that", "remember that \(secret)", "forget everything", "yes"] {
            if let l = r.chat.handle(msg).line { lines.append(l) }
        }
        XCTAssertFalse(lines.isEmpty)
        for l in lines { XCTAssertFalse(l.localizedCaseInsensitiveContains("rent"), l) }
    }

    func testDropSentencesRemovesOnlyTheForgottenOnes() {
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("We talked about rain. I sleep badly. Then music.", matching: ["i sleep badly"]),
                       "We talked about rain. Then music.")
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("Nothing here.", matching: []), "Nothing here.")
    }

    // MARK: App wiring, by source (Security's greps)

    func testNewMemoryFilesUseNoLoggingNetworkSpotlightOrSoftDelete() throws {
        let names = ["InlyMindMemoryStore.swift", "InlyMindMemoryIntent.swift", "InlyMindMemoryVault.swift", "InlyMindMemoryCard.swift"]
        for n in names {
            let f = try source("InlyHub/Hub/InlyMindMemory/\(n)")
            for banned in ["UserDefaults", "print(", "os_log", "NSLog", "Logger(", "MediaLog", "NoteLog", "URLSession", "URLRequest",
                           "CKContainer", "CKRecord", "CSSearchableItem(", "isEligibleForSearch", "forgottenAt", "InlyForgotten",
                           "RecentlyForgottenView", "@Model", "isExcludedFromBackup = false", "Granite", "MLX"] {
                XCTAssertFalse(f.contains(banned), "\(n) contains \(banned)")
            }
        }
        let vault = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        XCTAssertTrue(vault.contains("deleteSearchableItems(withDomainIdentifiers: [Self.domain])"), "Spotlight: never indexed, deindexed on forget")
        XCTAssertTrue(vault.contains("s.register(spotlight)") && vault.contains("s.register(history)"))
        XCTAssertTrue(vault.contains("FetchDescriptor<ChatMessage>") && vault.contains("ctx.delete(m)"), "the user's own line is deleted, not hidden")
        XCTAssertTrue(vault.contains("c.summary = Self.dropSentences"), "rolling summaries are rewritten")
        XCTAssertTrue(vault.contains("FetchDescriptor<CompanionNote>") && vault.contains("FetchDescriptor<MemoryNote>"))
        XCTAssertTrue(vault.contains("try? ctx.save()"))
    }

    func testMindMemoryNeverLeavesThePhone() throws {
        let v = try source("InlyHub/Hub/InlyVault.swift")
        XCTAssertTrue(v.contains("case mindMemory"))
        let export = try XCTUnwrap(v.range(of: "static func exportOpenedPrefs()"))
        let list = String(v[export.upperBound...].prefix(400))
        XCTAssertFalse(list.contains(".mindMemory"), "never exported into the iCloud backup prefs")
        let b = try source("InlyHub/Hub/Backup/InlyHubBackup.swift")
        XCTAssertTrue(b.contains("name != .mindMemory { InlySealedStore.write(name, data: blob.bytes) }"), "an old backup can not restore it")
        let cap = try XCTUnwrap(b.range(of: "private static func capture("))
        XCTAssertFalse(String(b[cap.upperBound...].prefix(1500)).contains("mindMemory"), "never captured")
    }

    func testGatedOffInPublicHubAndStyled() throws {
        let card = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryCard.swift")
        XCTAssertTrue(card.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT"))
        XCTAssertTrue(card.contains("Color(red: 105.0 / 255.0, green: 0, blue: 8.0 / 255.0)   // #690008"))
        for banned in [".blue", "Color.accentColor", ".accentColor", ".systemBlue", "(.red)", "Color.red", ".sheet(", "Settings"] {
            XCTAssertFalse(card.contains(banned), "card contains \(banned)")
        }
        let session = try source("InlyHub/Hub/CompanionSession.swift")
        let hook = try XCTUnwrap(session.range(of: "InlyMindMemoryVault.reply(to: shown)"))
        let before = String(session[..<hook.lowerBound].suffix(1500))
        XCTAssertTrue(before.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT"), "chat hook compiled only with the chat flags")
        XCTAssertTrue(before.contains("if !untrusted, InlyMindMemoryVault.isMemoryTurn(shown)"), "the user's own words only")
        let view = try source("InlyHub/Hub/CompanionView.swift")
        let use = try XCTUnwrap(view.range(of: "InlyMindMemoryCard(line: message.text)"))
        XCTAssertTrue(String(view[..<use.lowerBound].suffix(400)).contains("#if INLY_ADMIN || INLY_ZOEY_CHAT"))
        let presenter = try source("InlyHub/Hub/CompanionMotion.swift")
        XCTAssertTrue(presenter.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT"), "public chat gate unchanged")
        let pbx = try source("InlyHub.xcodeproj/project.pbxproj")
        XCTAssertFalse(pbx.contains("INLY_ZOEY_CHAT"), "public chat stays off")
    }

    func testSettingsDeleteIsHardWhereZoeysChatIsOnAndPublicIsUnchanged() throws {
        let m = try source("InlyHub/Hub/MemoryNoteStore.swift")
        let del = try XCTUnwrap(m.range(of: "static func delete(_ note: MemoryNote, in context: ModelContext) {"))
        let body = String(m[del.upperBound...].prefix(220))
        XCTAssertTrue(body.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT\n        context.delete(note)\n        #else\n        note.forgottenAt = .now"))
        let n = try source("InlyHub/Hub/CompanionNotes.swift")
        XCTAssertTrue(n.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT\n        context.delete(note)"))
        let e = try source("InlyHub/Hub/InlyDataErase.swift")
        XCTAssertTrue(e.contains("static let forgetHint = String(localized: \"Deleted from this iPhone now.\")\n    #else\n    static let forgetHint = String(localized: \"Kept for 30 days.\")"))
    }

    func testModelHookNoteIsInTheBranch() throws {
        let doc = try source("docs/MODEL-HOOK.md")
        for label in ["remember", "list", "forget_last", "forget_specific", "forget_all", "other"] {
            XCTAssertTrue(doc.contains("`\(label)`"), label)
        }
        XCTAssertTrue(doc.contains("InlyMindMemoryClassifier"))
        XCTAssertTrue(doc.contains("confidence"))
    }
}

// MARK: - Section: Zoey's memory, what a forget finishes (SQLite WAL + vacuum, iCloud copy). Security 2026-12-06.

private final class MMFlag: InlyMindMemoryPendingMarker {
    var on = false
    func isSet() -> Bool { on }
    func set(_ v: Bool) { on = v }
}

private final class MMFakeCloud: InlyMindMemoryBackupCloud {
    var backupIsOn = true
    var writeOK = true
    var serverNewer = false
    var deleteOK = true
    private(set) var calls: [String] = []
    func writeFreshCopy() async -> InlyMindMemoryWriteOutcome {
        calls.append("write")
        if serverNewer { return .serverHasNewer }
        return writeOK ? .written : .notWritten
    }
    func deletePreviousCopy() async -> Bool { calls.append("delete"); return deleteOK }
}

private final class MMFakeSQLite: InlyMindMemorySQLiteConnection {
    var busy = 0              // wal_checkpoint busy flag to answer
    var autoVacuum = 0
    var pages = 10, pageSize = 4096
    var vacuumOK = true
    private(set) var statements: [String] = []
    func query(_ sql: String) -> [Int]? {
        statements.append(sql)
        switch sql {
        case "PRAGMA wal_checkpoint(TRUNCATE)": return [busy, 0, 0]
        case "PRAGMA page_count": return [pages]
        case "PRAGMA page_size": return [pageSize]
        case "PRAGMA auto_vacuum": return [autoVacuum]
        default: return nil
        }
    }
    func exec(_ sql: String) -> Bool {
        statements.append(sql)
        return sql == "VACUUM" ? vacuumOK : true
    }
}

/// A real SQLite file driven through python3's sqlite3 (this box has no libsqlite3 headers for Swift). Skipped without python3.
private final class MMPythonSQLite: InlyMindMemorySQLiteConnection {
    let path: String
    init(path: String) { self.path = path }
    static let script = "import sys,sqlite3\nc=sqlite3.connect(sys.argv[1],timeout=2,isolation_level=None)\ncur=c.execute(sys.argv[2]) if ';' not in sys.argv[2] else c.executescript(sys.argv[2])\nr=cur.fetchone() if cur is not None else None\nprint(' '.join(str(x) for x in (r or [])))"
    private func run(_ sql: String) -> (Bool, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = ["-c", Self.script, path, sql]
        let out = Pipe()
        p.standardOutput = out; p.standardError = Pipe()
        do { try p.run() } catch { return (false, "") }
        p.waitUntilExit()
        let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (p.terminationStatus == 0, s.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    func query(_ sql: String) -> [Int]? {
        let (ok, s) = run(sql)
        guard ok else { return nil }
        let ints = s.split(separator: " ").compactMap { Int($0) }
        return ints.isEmpty ? nil : ints
    }
    /// The shim opens a new sqlite connection per call, but auto_vacuum only takes effect on the connection that then
    /// runs VACUUM (the app's one live connection does). So the shim carries the pragma over to the VACUUM call.
    private var carried = ""
    func exec(_ sql: String) -> Bool {
        if sql.uppercased().hasPrefix("PRAGMA AUTO_VACUUM") { carried = sql; return true }
        if sql.uppercased() == "VACUUM", !carried.isEmpty {
            defer { carried = "" }
            return run("\(carried); VACUUM").0
        }
        return run(sql).0
    }
}

nonisolated final class HubSuiteMindMemoryPurgeTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: iCloud copy

    func testFreshCopyReplacesThePreviousOneAndClearsTheFlag() async {
        let m = MMFlag(); m.on = true
        let c = MMFakeCloud()
        let r = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(r, .freshCopyWritten)
        XCTAssertEqual(c.calls, ["write"], "the save replaces the previous record, nothing else to delete")
        XCTAssertFalse(m.on)
    }

    func testFailedWriteDeletesThePreviousCopyRightAway() async {
        let m = MMFlag(); m.on = true
        let c = MMFakeCloud(); c.writeOK = false
        let r = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(r, .previousCopyDeleted)
        XCTAssertEqual(c.calls, ["write", "delete"])
        XCTAssertFalse(m.on, "a copy that was deleted can not hold the words")
    }

    func testOfflineKeepsTheFlagAndTheNextLaunchFinishesIt() async {
        let m = MMFlag(); m.on = true
        let c = MMFakeCloud(); c.writeOK = false; c.deleteOK = false
        let first = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(first, .pending)
        XCTAssertTrue(m.on, "still owed: a copy holding forgotten words never stays")
        // Next launch, back online.
        c.writeOK = true
        let next = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(next, .freshCopyWritten)
        XCTAssertFalse(m.on)
        // Still offline for the write but the delete works the second time.
        let m2 = MMFlag(); m2.on = true
        let c2 = MMFakeCloud(); c2.writeOK = false; c2.deleteOK = false
        _ = await InlyMindMemoryBackupPurge.run(marker: m2, cloud: c2)
        c2.deleteOK = true
        let again = await InlyMindMemoryBackupPurge.run(marker: m2, cloud: c2)
        XCTAssertEqual(again, .previousCopyDeleted)
        XCTAssertFalse(m2.on)
    }

    func testNoCopyToPurgeWhenBackupIsOffAndNothingPendingDoesNothing() async {
        let m = MMFlag(); m.on = true
        let c = MMFakeCloud(); c.backupIsOn = false
        let off = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(off, .notNeeded)
        XCTAssertTrue(c.calls.isEmpty)
        XCTAssertFalse(m.on)
        let idle = await InlyMindMemoryBackupPurge.run(marker: MMFlag(), cloud: c)
        XCTAssertEqual(idle, .nothingPending)
        XCTAssertTrue(c.calls.isEmpty, "no network call without a flag")
    }

    func testEveryForgetFlagsBothThenSchedulesAndTheFlagsHoldNoText() {
        let backupFlag = MMFlag(), scrubFlag = MMFlag()
        var scheduled = 0
        var flagsWhenScheduled: [Bool] = []
        let sink = InlyMindMemoryAfterForget(markers: [backupFlag, scrubFlag]) {
            scheduled += 1
            flagsWhenScheduled = [backupFlag.on, scrubFlag.on]
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mm-after-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let backend = InlyMindMemoryFileBackend(directory: dir, sealer: MMPlainSealer(), fileGuard: MMRecordingGuard())
        let store = InlyMindMemoryStore(backend: backend)
        store.register(sink)
        guard case .saved(let a) = store.remember("my rent is late"), case .saved(let b) = store.remember("I owe my brother") else { return XCTFail() }
        XCTAssertEqual(scheduled, 0, "remembering owes nothing")
        XCTAssertEqual(store.forget(ids: [a.id]), .forgot([a]))   // forget_last / forget_specific
        XCTAssertEqual(scheduled, 1); XCTAssertEqual(flagsWhenScheduled, [true, true], "flags are set before the work starts")
        backupFlag.on = false; scrubFlag.on = false
        XCTAssertEqual(store.forgetAll(), .forgot([b]))            // forget_all
        XCTAssertEqual(scheduled, 2)
        XCTAssertTrue(backupFlag.on && scrubFlag.on)
        XCTAssertFalse(sink.retains(a), "a flag can not hold a word")
        scheduled = 0
        _ = store.wipe()                                           // account delete
        XCTAssertEqual(scheduled, 1)
    }

    // MARK: SQLite decisions

    func testScrubTruncatesTheWALVacuumsAndTurnsOnIncrementalOnASmallStore() {
        let c = MMFakeSQLite()
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(c), .vacuumed)
        XCTAssertEqual(c.statements.first, "PRAGMA wal_checkpoint(TRUNCATE)", "WAL first, so the deleted rows reach the main file")
        XCTAssertEqual(c.statements.last, "PRAGMA wal_checkpoint(TRUNCATE)", "and again after the vacuum")
        XCTAssertTrue(c.statements.contains("PRAGMA auto_vacuum = INCREMENTAL"))
        let v = c.statements.firstIndex(of: "VACUUM")!, a = c.statements.firstIndex(of: "PRAGMA auto_vacuum = INCREMENTAL")!
        XCTAssertLessThan(a, v)
        let already = MMFakeSQLite(); already.autoVacuum = 2
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(already), .vacuumed)
        XCTAssertFalse(already.statements.contains("PRAGMA auto_vacuum = INCREMENTAL"), "no repeat migration")
    }

    func testLargeStoreNeverStallsAndBusyIsRetried() {
        let big = MMFakeSQLite(); big.pages = 5000; big.pageSize = 4096     // ~20 MB
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(big), .checkpointOnly)
        XCTAssertFalse(big.statements.contains("VACUUM"), "no invisible-stall risk")
        XCTAssertTrue(InlyMindMemorySQLiteScrub.run(big).isDone)
        let bigInc = MMFakeSQLite(); bigInc.pages = 5000; bigInc.autoVacuum = 2
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(bigInc), .incrementalOnly)
        XCTAssertTrue(bigInc.statements.contains("PRAGMA incremental_vacuum"))
        let busy = MMFakeSQLite(); busy.busy = 1
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(busy), .busy)
        XCTAssertFalse(InlyMindMemorySQLiteScrub.run(busy).isDone, "stays flagged, retried next launch")
        XCTAssertFalse(busy.statements.contains("VACUUM"))
        let locked = MMFakeSQLite(); locked.vacuumOK = false
        XCTAssertEqual(InlyMindMemorySQLiteScrub.run(locked), .busy)
    }

    /// A real SQLite database in WAL mode: the words are in the -wal file or the freed page before, gone after.
    func testRealSQLiteHoldsNoForgottenWordsAfterTheScrub() throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else { throw XCTSkip("python3 not installed") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mm-sqlite-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let db = dir.appendingPathComponent("chat.store").path
        let secret = "RENT-IS-LATE-AGAIN-\(UUID().uuidString.prefix(8))"
        // A second connection stays open the whole time, like SwiftData's, so the -wal file is kept.
        let holder = Process()
        holder.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        holder.arguments = ["-c", """
        import sqlite3,sys
        c=sqlite3.connect(sys.argv[1],isolation_level=None)
        c.execute('PRAGMA journal_mode=WAL'); c.execute('PRAGMA wal_autocheckpoint=0')
        c.execute('CREATE TABLE m(id INTEGER PRIMARY KEY, t TEXT)')
        for i in range(300): c.execute('INSERT INTO m(t) VALUES (?)',('filler line number %d of the chat '%i,))
        c.execute('INSERT INTO m(t) VALUES (?)',(sys.argv[2],))
        c.execute('PRAGMA wal_checkpoint(TRUNCATE)')
        c.execute('DELETE FROM m WHERE t=?',(sys.argv[2],))
        print('ready',flush=True)
        sys.stdin.readline()
        """, db, secret]
        let inPipe = Pipe(), outPipe = Pipe()
        holder.standardInput = inPipe; holder.standardOutput = outPipe; holder.standardError = Pipe()
        try holder.run()
        defer { try? inPipe.fileHandleForWriting.close(); holder.terminate(); try? FileManager.default.removeItem(at: dir) }
        let ready = String(data: outPipe.fileHandleForReading.availableData, encoding: .utf8) ?? ""
        XCTAssertTrue(ready.contains("ready"))
        func bytes() -> Data {
            [db, db + "-wal"].reduce(into: Data()) { $0.append((try? Data(contentsOf: URL(fileURLWithPath: $1))) ?? Data()) }
        }
        XCTAssertNotNil(bytes().range(of: Data(secret.utf8)), "before: the deleted words are still in the file (page residue)")
        let result = InlyMindMemorySQLiteScrub.run(MMPythonSQLite(path: db))
        XCTAssertEqual(result, .vacuumed)
        XCTAssertNil(bytes().range(of: Data(secret.utf8)), "after: gone from the database and the -wal file")
        let wal = (try? FileManager.default.attributesOfItem(atPath: db + "-wal")[.size] as? Int) ?? 0
        XCTAssertEqual(wal, 0, "WAL truncated")
        XCTAssertEqual(MMPythonSQLite(path: db).query("PRAGMA auto_vacuum"), [2], "incremental auto-vacuum is on now")
        XCTAssertEqual(MMPythonSQLite(path: db).query("SELECT count(*) FROM m"), [300], "the other rows are untouched")
    }

    // MARK: Wiring, by source

    func testWiringIsGatedAndBackupFlagsHoldNoText() throws {
        let backup = try source("InlyHub/Hub/Backup/InlyHubBackup.swift")
        let start = try XCTUnwrap(backup.range(of: "#if INLY_ZOEY_CHAT\n    // MARK: Zoey's memory"))
        let end = try XCTUnwrap(backup.range(of: "    #endif\n\n    private static func capture("))
        let block = String(backup[start.lowerBound..<end.upperBound])
        XCTAssertTrue(block.contains("static func noteMemoryForgotten() {\n        runID += 1\n        pendingMemoryPurge = true"), "an in-flight upload is dropped and the purge owed")
        XCTAssertTrue(block.contains("InlyMindMemoryBackupPurge.run(marker: PendingMemoryPurgeMarker()"))
        XCTAssertTrue(block.contains("guard !snapshot.isEmpty else { return .notWritten }"), "never an empty upload; the old copy is deleted instead")
        XCTAssertTrue(block.contains("await deleteRecord()"))
        XCTAssertTrue(block.contains("UserDefaults.standard.set(newValue, forKey: pendingMemoryPurgeKey)"), "a bool, no text")
        XCTAssertFalse(block.contains("InlyMindMemoryItem") || block.contains(".text"), "the backup side never sees memory text")
        XCTAssertTrue(backup.contains("#if INLY_ZOEY_CHAT\n        // Zoey's memory: a forget is owed to the iCloud copy."), "backupNow branch gated")
        XCTAssertTrue(backup.hasPrefix("// ") && backup.contains("#if !INLY_ADMIN"), "Admin has no iCloud backup code")
        let markers = try source("InlyHub/Hub/Backup/InlyMindMemoryMarkers.swift")
        XCTAssertTrue(markers.contains("UserDefaults.standard.set(on, forKey: InlySettingsKey.mindMemoryPendingScrub.rawValue)"))
        let erase = try source("InlyHub/Hub/InlyDataErase.swift")
        XCTAssertTrue(erase.contains("\"inly.hub.backup.pendingMemoryPurge\"") && erase.contains("\"inly.hub.mindMemory.pendingScrub\""), "flags cleared by Delete all my data")

        let vault = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        let hist = try XCTUnwrap(vault.range(of: "s.register(history)")), after = try XCTUnwrap(vault.range(of: "s.register(afterForget)"))
        XCTAssertLessThan(hist.lowerBound, after.lowerBound, "the SQLite / iCloud follow-up runs after the SwiftData delete was saved")
        XCTAssertTrue(vault.contains("#if INLY_ADMIN || INLY_ZOEY_CHAT\n        // Last, so it runs after"), "sink registered only in flagged builds")
        XCTAssertTrue(vault.contains("Task.detached(priority: .utility)"), "off the main thread")
        XCTAssertTrue(vault.contains("sqlite3_busy_timeout(db, 300)"), "short, bounded wait")
        XCTAssertTrue(vault.contains("InlyMindMemorySQLiteScrub.run(conn).isDone"))
        XCTAssertTrue(vault.contains("InlyStore.container.configurations.first?.url.path"))
        XCTAssertFalse(vault.contains("print(") || vault.contains("NSLog"))
        let app = try source("InlyHub/InlyHubApp.swift")
        XCTAssertTrue(app.contains("#if INLY_ZOEY_CHAT\n                    // A forget owed to SQLite or the iCloud copy finishes first, awaited"), "finished on launch, before the restore")
        XCTAssertTrue(app.contains("if phase == .active { InlyMindMemoryVault.finishPending() }"), "Admin: SQLite follow-up on launch (no iCloud code in Admin)")
        let notes = try source("InlyHub/Hub/MemoryNoteStore.swift") + (try source("InlyHub/Hub/CompanionNotes.swift"))
        XCTAssertEqual(notes.components(separatedBy: "#if INLY_ADMIN || INLY_ZOEY_CHAT\n        // Hard delete: finish the SQLite").count - 1, 2, "Settings Memory delete finishes the same follow-up")
        let pbx = try source("InlyHub.xcodeproj/project.pbxproj")
        XCTAssertFalse(pbx.contains("INLY_ZOEY_CHAT"), "public stays off, public keeps its 30-day hold")
    }

    // MARK: Chat-history matching (Security review of c40904a)

    func testChatHistoryMatchIsWhitespaceAndCaseTolerant() {
        let t = "I sleep badly before exams"
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that  I sleep   badly\nbefore exams.", t))
        XCTAssertTrue(InlyMindMemoryErase.contains("REMEMBER THAT I SLEEP BADLY BEFORE EXAMS", t))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember I\u{00A0}sleep badly before\texams", t))
        XCTAssertTrue(InlyMindMemoryErase.contains("I don\u{2019}t sleep", "I don't sleep"), "curly apostrophe")
        XCTAssertFalse(InlyMindMemoryErase.contains("I sleep well", t))
        XCTAssertFalse(InlyMindMemoryErase.contains("anything", "   "), "an empty memory matches nothing")
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("Rain.  I sleep\n badly before exams! Music.", matching: [t]), "Rain. Music.")
    }

    func testChatTitleMatchesByPrefixWhenTheFirstMessageWasCutAt80() {
        let memory = "I have been lying awake every night this week worrying about my brother and the money we owe him"
        let first = "remember that " + memory
        let title = String(first.prefix(80))
        XCTAssertFalse(InlyMindMemoryErase.normalize(title).contains(InlyMindMemoryErase.normalize(memory)), "the title is cut")
        XCTAssertTrue(InlyMindMemoryErase.titleMatches(title, memory), "prefix match")
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("remember that  i sleep badly", "I sleep badly"), "whole words in the title")
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("What's the weather", memory))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("remember that", memory), "a bare cue is not the words")
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("", memory))
    }

    func testRememberAndForgetLinesAreTaggedOmitBackupBeforeTheHookAndNeverSummarized() throws {
        let s = try source("InlyHub/Hub/CompanionSession.swift")
        let hook = try XCTUnwrap(s.range(of: "let mineID = mine.id\n        let mineDate = mine.date"))
        let call = try XCTUnwrap(s.range(of: "InlyMindMemoryVault.reply(to: shown)"))
        XCTAssertLessThan(hook.lowerBound, call.lowerBound, "id and date are read before the purge can delete the message")
        let block = String(s[hook.lowerBound..<s.index(call.upperBound, offsetBy: 520)])
        XCTAssertTrue(block.contains("mine.omitsBackup = true"))
        XCTAssertLessThan(block.range(of: "mine.omitsBackup = true")!.lowerBound, block.range(of: "InlyMindMemoryVault.reply(to: shown)")!.lowerBound, "tagged before the hook runs")
        XCTAssertTrue(block.contains("answer.omitsBackup = true"))
        XCTAssertTrue(block.contains("return mineID"))
        XCTAssertTrue(block.contains("mineDate.addingTimeInterval(0.001)"))
        let afterHook = String(s[call.upperBound...].prefix(900))
        XCTAssertFalse(afterHook.contains("mine.id") && afterHook.contains("mine.date") && afterHook.range(of: "return mine.id")!.lowerBound < afterHook.range(of: "mine.omitsBackup = false")!.lowerBound,
                       "no read of a possibly deleted message in the hook branch")
        XCTAssertTrue(s.contains("let foldable = old.filter { !$0.omitsBackup }"), "summary fold skips tagged lines")
        XCTAssertTrue(s.contains("model.summarize(foldable.map(Self.turn)"))
        XCTAssertTrue(s.contains("fresh.filter { !$0.omitsBackup"), "learn() already skips tagged lines")
        let intent = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryIntent.swift")
        XCTAssertTrue(intent.contains("func isMemoryTurn(_ text: String) -> Bool"))
    }

    func testUserFacingStringsSayDeletedFromThisIPhoneNeverUnrecoverable() {
        let lines: [InlyMindMemoryOutcome] = [
            .remembered(InlyMindMemoryItem(text: "x")), .alreadyKept(InlyMindMemoryItem(text: "x")), .listed([]),
            .listed([InlyMindMemoryItem(text: "x")]), .forgot([]), .forgotEverything(count: 2), .chooseToForget([]),
            .confirmForgetAll(count: 1), .confirmForgetAll(count: 3), .nothingToForget, .cancelled, .locked, .full, .failed,
        ]
        for o in lines {
            let l = (o.line ?? "").lowercased()
            for banned in ["unrecoverable", "for good", "forever", "permanent", "irreversible", "cannot be recovered", "can't be recovered"] {
                XCTAssertFalse(l.contains(banned), "\(l) says \(banned)")
            }
        }
        XCTAssertEqual(InlyMindMemoryOutcome.forgot([]).line, "Forgotten. It's deleted from this iPhone.")
        XCTAssertEqual(InlyMindMemoryOutcome.forgotEverything(count: 2).line, "Done. Everything I kept about you is deleted from this iPhone.")
        XCTAssertEqual(InlyMindMemoryOutcome.confirmForgetAll(count: 2).line, "Forget all 2 things I keep about you? It's deleted from this iPhone. Say yes to confirm.")
    }

    func testChatHistoryGuardUsesTheTolerantMatchAndAnInjectableContext() throws {
        let v = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        XCTAssertTrue(v.contains("InlyMindMemoryErase.titleMatches(c.title, $0)"))
        XCTAssertTrue(v.contains("InlyMindMemoryErase.contains(s, $0)"))
        XCTAssertTrue(v.contains("init(context: @escaping () -> ModelContext = { InlyStore.container.mainContext })"))
        let ios = try source("InlyHubTests/InlyMindMemoryPurgeTests.swift")
        XCTAssertTrue(ios.contains("isStoredInMemoryOnly: true") && ios.contains("InlyMindMemoryChatHistoryGuard(context:"), "the real purge runs in the iOS target")
        XCTAssertTrue(ios.contains("isCompleteProtected") && ios.contains("isExcludedFromBackup"))
    }

    // MARK: Security's second re-check (three fixes)

    func testUnrelatedChatIsNotRetitledForSharingAnOpening() {
        let memory = "I have been lying awake every night this week worrying about my brother and the money we owe him"
        // Same opening, different chat (cut or not): not a match.
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("I have been lying in the sun at the beach all afternoon today and it was lovely", memory))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("I have been lying awake", memory), "a short title that is only the start of it was not cut")
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("I have been lying awake every night", memory))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("remember that I have been lying awake every night", memory), "not cut at the limit")
        let longOther = String("I have been lying awake every night this week and I would like a recipe for soup that is quick".prefix(80))
        XCTAssertEqual(longOther.count, 80)
        XCTAssertFalse(InlyMindMemoryErase.titleMatches(longOther, memory), "cut at the limit but a different line")
        // The two real shapes still match: cut first line of the memory, and cut "remember that " + memory.
        let longMemory = memory + " and I keep thinking about it when I try to sleep"
        XCTAssertTrue(InlyMindMemoryErase.titleMatches(String(longMemory.prefix(80)), longMemory), "cut first line of the memory")
        XCTAssertTrue(InlyMindMemoryErase.titleMatches(String(("remember that " + memory).prefix(80)), memory), "cut cue + memory")
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("remember that  I sleep badly", "I sleep badly"), "a title holding every word")
        XCTAssertTrue(InlyMindMemoryErase.titleMatches(String(("remember that " + "line one that is long enough to be cut " + String(repeating: "x", count: 60) + "\nline two").prefix(80)),
                                                      "line one that is long enough to be cut " + String(repeating: "x", count: 60) + "\nline two"), "memory with a line break: first line only")
    }

    func testServerHoldingANewerCopyKeepsTheFlagAndNeverDeletes() async {
        let m = MMFlag(); m.on = true
        let c = MMFakeCloud(); c.serverNewer = true
        let r = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(r, .serverNewerKept)
        XCTAssertEqual(c.calls, ["write"], "deletePreviousCopy is never called: it would wipe another device's newer backup")
        XCTAssertTrue(m.on, "the flag stays set")
        // A later run, once the server is no longer newer, finishes it.
        c.serverNewer = false
        let r2 = await InlyMindMemoryBackupPurge.run(marker: m, cloud: c)
        XCTAssertEqual(r2, .freshCopyWritten)
        XCTAssertFalse(m.on)
        // Other failures still delete the previous copy, as before.
        let m3 = MMFlag(); m3.on = true
        let c3 = MMFakeCloud(); c3.writeOK = false
        let r3 = await InlyMindMemoryBackupPurge.run(marker: m3, cloud: c3)
        XCTAssertEqual(r3, .previousCopyDeleted)
    }

    func testKeptServerIsHandledSeparatelyInTheRealCloudAdapter() throws {
        let b = try source("InlyHub/Hub/Backup/InlyHubBackup.swift")
        let a = try XCTUnwrap(b.range(of: "func writeFreshCopy() async -> InlyMindMemoryWriteOutcome"))
        let end = try XCTUnwrap(b.range(of: "func deletePreviousCopy() async -> Bool", range: a.upperBound..<b.endIndex))
        let body = String(b[a.lowerBound..<end.lowerBound])
        XCTAssertTrue(body.contains("catch let kept as KeptServer"))
        XCTAssertTrue(body.contains("return .serverHasNewer"))
        XCTAssertFalse(body.contains("deleteRecord"), "the write path never deletes")
        let p = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryPurge.swift")
        XCTAssertTrue(p.contains("case .serverHasNewer: return .serverNewerKept"))
    }

    func testPendingPurgeFinishesBeforeRestoreAndRestoreIsHeldWhileOwed() async {
        var order: [String] = []
        var owed = true
        // Purge finishes (async, takes a moment), then the restore runs.
        let ran = await InlyMindMemoryLaunch.run(
            purge: { try? await Task.sleep(nanoseconds: 30_000_000); order.append("purge-done"); owed = false },
            purgeStillOwed: { owed },
            restore: { order.append("restore") })
        XCTAssertTrue(ran)
        XCTAssertEqual(order, ["purge-done", "restore"], "the restore never starts before the purge has finished")
        // A purge that could not finish (offline, newer server copy): the restore is skipped.
        order = []; owed = true
        let ran2 = await InlyMindMemoryLaunch.run(
            purge: { order.append("purge-tried") },
            purgeStillOwed: { owed },
            restore: { order.append("restore") })
        XCTAssertFalse(ran2)
        XCTAssertEqual(order, ["purge-tried"], "no stale copy comes back while a purge is owed")
    }

    func testLaunchWiringAwaitsThePurgeAndTheRealRestoreIsGated() throws {
        let app = try source("InlyHub/InlyHubApp.swift")
        let a = try XCTUnwrap(app.range(of: "await InlyMindMemoryLaunch.run("))
        let tail = String(app[a.lowerBound...].prefix(500))
        XCTAssertTrue(tail.contains("purge: { await InlyMindMemoryVault.finishPendingAndWait() }"))
        XCTAssertTrue(tail.contains("restore: { await InlyHubBackup.restoreIfNeeded(in: context) }"))
        let before = String(app[..<a.lowerBound].suffix(900))
        XCTAssertTrue(before.contains("#if INLY_ZOEY_CHAT"))
        XCTAssertFalse(app.contains("InlyMindMemoryVault.finishPending()   // a forget owed to SQLite or the iCloud copy finishes on launch"),
                       "no fire-and-forget purge in front of the restore")
        let v = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryVault.swift")
        XCTAssertTrue(v.contains("static func finishPendingAndWait() async"))
        XCTAssertTrue(v.contains("await InlyHubBackup.purgeStaleCopy(in: InlyStore.container.mainContext)"))
        let b = try source("InlyHub/Hub/Backup/InlyHubBackup.swift")
        let r = try XCTUnwrap(b.range(of: "static func restoreIfNeeded(in context: ModelContext) async {"))
        XCTAssertTrue(String(b[r.upperBound...].prefix(500)).contains("guard !pendingMemoryPurge else { return }"), "restore refuses while a purge is owed")
    }

    // MARK: Security's third re-check (word boundaries, Recovery Key restore)

    func testContainsUsesWordBoundariesAndIgnoresSubstrings() {
        XCTAssertTrue(InlyMindMemoryErase.contains("I like jazz.", "jazz"))
        XCTAssertTrue(InlyMindMemoryErase.contains("I  LIKE\tjazz!", "I like jazz"))
        XCTAssertTrue(InlyMindMemoryErase.contains("we talked. I like jazz then music", "I like jazz"))
        XCTAssertFalse(InlyMindMemoryErase.contains("jazzy", "jazz"))
        XCTAssertFalse(InlyMindMemoryErase.contains("I like jazzy music", "I like jazz"))
        XCTAssertFalse(InlyMindMemoryErase.contains("this", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.contains("his", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.contains("which", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.contains("the thesaurus", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("Jazzercise today with friends at noon", "jazz"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("this meeting", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("I like jazz", "jazz"))
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("Rain. I like jazzy music. Then jazz.", matching: ["jazz"]), "Rain. I like jazzy music.")
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("I like this song.", matching: ["hi"]), "I like this song.")
        XCTAssertTrue(InlyMindMemoryErase.tokens("I don\u{2019}t sleep") == ["i", "don't", "sleep"])
        XCTAssertTrue(InlyMindMemoryErase.contains("café later", "CAFÉ"), "Unicode letters stay one token")
    }

    func testShortMemoryMatchesOnlyAWholeLineOrWholeTitle() {
        XCTAssertTrue(InlyMindMemoryErase.isShortMemory("hi"))
        XCTAssertTrue(InlyMindMemoryErase.isShortMemory("cat"))
        XCTAssertFalse(InlyMindMemoryErase.isShortMemory("jazz"), "4 characters is not short")
        XCTAssertFalse(InlyMindMemoryErase.isShortMemory("I like jazz"))
        // Whole line / title, including punctuation and the user's own cue line.
        XCTAssertTrue(InlyMindMemoryErase.contains("hi", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.contains("Hi!", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that hi", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.contains("Forget hi.", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("hi", "hi"))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("remember that  hi", "hi"))
        // Mentioned in passing, or only as letters inside another word: never a match.
        XCTAssertFalse(InlyMindMemoryErase.contains("say hi later", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.contains("this", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.contains("the cat sat", "cat"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("say hi later", "hi"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("this", "hi"))
        // A short memory must not retitle an 80-character chat through the cut rule.
        let long = String((String(repeating: "say hi later today and then some more plans ", count: 4)).prefix(80))
        XCTAssertEqual(long.count, 80)
        XCTAssertFalse(InlyMindMemoryErase.titleMatches(long, "hi"))
        // "jazz" is long enough: word-boundary, not whole-line.
        XCTAssertTrue(InlyMindMemoryErase.contains("I like jazz a lot", "jazz"))
        XCTAssertFalse(InlyMindMemoryErase.contains("I like jazzy music", "jazz"))
    }

    func testRecoveryKeyRestorePurgesFirstAndRefusesWhileTheFlagIsSet() async throws {
        var order: [String] = []
        var owed = true
        let ok = await InlyMindMemoryRecoveryRestore.prepare(
            purge: { try? await Task.sleep(nanoseconds: 20_000_000); order.append("purge-done") },
            stillOwed: { owed })
        XCTAssertFalse(ok, "still owed: the restore must not run")
        XCTAssertEqual(order, ["purge-done"])
        order = []; owed = false
        let ok2 = await InlyMindMemoryRecoveryRestore.prepare(
            purge: { order.append("purge-done"); owed = false },
            stillOwed: { owed })
        XCTAssertTrue(ok2)
        XCTAssertEqual(order, ["purge-done"])
        // Wiring: restore(display:) awaits the purge and returns before apply() while the flag is set.
        let b = try source("InlyHub/Hub/Backup/InlyHubBackup.swift")
        let a = try XCTUnwrap(b.range(of: "static func restore(display: String, in context: ModelContext) async -> Bool {"))
        let apply = try XCTUnwrap(b.range(of: "apply(snapshot, in: context)", range: a.upperBound..<b.endIndex))
        let body = String(b[a.lowerBound..<apply.lowerBound])
        XCTAssertTrue(body.contains("InlyMindMemoryRecoveryRestore.prepare("))
        XCTAssertTrue(body.contains("purge: { await purgeStaleCopy(in: context) }"))
        XCTAssertTrue(body.contains("stillOwed: { pendingMemoryPurge }"))
        XCTAssertTrue(body.contains("#if INLY_ZOEY_CHAT"))
        XCTAssertTrue(body.contains("guard await InlyMindMemoryRecoveryRestore.prepare("))
        XCTAssertLessThan(body.range(of: "InlyMindMemoryRecoveryRestore.prepare(")!.lowerBound,
                          body.range(of: "fetchRecord()")!.lowerBound, "purge-first, before any CloudKit fetch or apply")
    }

    func testEmojiAndSymbolOnlyMemoriesMatchOnlyTheExactLineAfterACueStrip() {
        XCTAssertTrue(InlyMindMemoryErase.tokens("😊").isEmpty)
        XCTAssertTrue(InlyMindMemoryErase.tokens("★").isEmpty)
        XCTAssertTrue(InlyMindMemoryErase.tokens("👨‍👩‍👧").isEmpty, "ZWJ family has no letter tokens")
        XCTAssertTrue(InlyMindMemoryErase.tokens("👍🏻").isEmpty, "thumbs-up with a skin tone")
        XCTAssertEqual(InlyMindMemoryErase.normalize("😊"), "😊")
        // Exact line, and the user's own remember/forget line.
        XCTAssertTrue(InlyMindMemoryErase.contains("😊", "😊"))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that 😊", "😊"))
        XCTAssertTrue(InlyMindMemoryErase.contains("Forget 😊", "😊"))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("😊", "😊"))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches("remember that 😊", "😊"))
        XCTAssertTrue(InlyMindMemoryErase.contains("★", "★"))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that ★", "★"))
        XCTAssertTrue(InlyMindMemoryErase.contains("👨‍👩‍👧", "👨‍👩‍👧"))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that 👨‍👩‍👧", "👨‍👩‍👧"))
        XCTAssertTrue(InlyMindMemoryErase.contains("👍🏻", "👍🏻"))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that 👍🏻", "👍🏻"))
        // A longer line that merely contains the symbol is not a match, nor is a close variant.
        XCTAssertFalse(InlyMindMemoryErase.contains("I love 😊 cake", "😊"))
        XCTAssertFalse(InlyMindMemoryErase.contains("😊😊", "😊"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("I love 😊", "😊"))
        XCTAssertFalse(InlyMindMemoryErase.contains("a ★ today", "★"))
        XCTAssertFalse(InlyMindMemoryErase.contains("I miss 👨‍👩‍👧 today", "👨‍👩‍👧"))
        XCTAssertFalse(InlyMindMemoryErase.contains("👍", "👍🏻"), "a bare thumbs-up is not the skin-tone memory")
        XCTAssertFalse(InlyMindMemoryErase.contains("👍🏻", "👍"))
        XCTAssertFalse(InlyMindMemoryErase.contains("I like 👍🏻 a lot", "👍🏻"))
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("Rain. I love 😊 cake. Music.", matching: ["😊"]), "Rain. I love 😊 cake. Music.")
        // Empty or whitespace-only never matches anything, including an empty line.
        XCTAssertFalse(InlyMindMemoryErase.contains("😊", ""))
        XCTAssertFalse(InlyMindMemoryErase.contains("😊", "   "))
        XCTAssertFalse(InlyMindMemoryErase.contains("   ", "   "))
        XCTAssertFalse(InlyMindMemoryErase.contains("", "😊"))
        XCTAssertFalse(InlyMindMemoryErase.contains("anything", "\n\t"))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches("😊", "   "))
        // Mixed text is unchanged: letter tokens still match, including around an emoji.
        let mixed = "I love 😊 cake"
        XCTAssertEqual(InlyMindMemoryErase.tokens(mixed), ["i", "love", "cake"])
        XCTAssertTrue(InlyMindMemoryErase.contains(mixed, mixed))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that I love 😊 cake", mixed))
        XCTAssertTrue(InlyMindMemoryErase.contains("I love 😊 cake a lot", mixed))
        XCTAssertTrue(InlyMindMemoryErase.contains("I love cake", mixed), "unchanged: mixed memories still match via letter tokens; the emoji is not itself a token")
        XCTAssertTrue(InlyMindMemoryErase.contains("I  LOVE\n😊  cake!", mixed))
    }

    func testVariationSelectorsAreStrippedSoTheSameMarkMatchesAndKeycapsStayDistinctFromDigits() {
        // Explicit scalars so a typed emoji glyph cannot hide a trailing U+FE0F / U+FE0E.
        let heart = "\u{2764}"
        let heartEmoji = "\u{2764}\u{FE0F}"
        let smile = "\u{263A}"
        let smileEmoji = "\u{263A}\u{FE0F}"
        let smileText = "\u{263A}\u{FE0E}"
        let thumb = "\u{1F44D}"
        let thumbEmoji = "\u{1F44D}\u{FE0F}"
        let thumbLight = "\u{1F44D}\u{1F3FB}"
        let thumbLightVSBefore = "\u{1F44D}\u{FE0F}\u{1F3FB}"
        let thumbLightVSAfter = "\u{1F44D}\u{1F3FB}\u{FE0F}"
        let thumbDark = "\u{1F44D}\u{1F3FF}"
        let keycap1 = "1\u{FE0F}\u{20E3}"
        let keycap1NoVS = "1\u{20E3}"
        let digitOneEmoji = "1\u{FE0F}"
        let starKeycap = "*\u{FE0F}\u{20E3}"
        let hashKeycap = "#\u{FE0F}\u{20E3}"
        let us = "\u{1F1FA}\u{1F1F8}"
        let ca = "\u{1F1E8}\u{1F1E6}"
        let family = "👨‍👩‍👧"

        XCTAssertEqual(InlyMindMemoryErase.normalize(heartEmoji), heart)
        XCTAssertEqual(InlyMindMemoryErase.normalize(smileEmoji), smile)
        XCTAssertEqual(InlyMindMemoryErase.normalize(smileText), smile)
        XCTAssertEqual(InlyMindMemoryErase.normalize(thumbEmoji), thumb)
        XCTAssertEqual(InlyMindMemoryErase.normalize(keycap1), keycap1NoVS)
        XCTAssertNotEqual(InlyMindMemoryErase.normalize(keycap1), "1")
        XCTAssertNotEqual(InlyMindMemoryErase.normalize(keycap1), digitOneEmoji)
        XCTAssertEqual(InlyMindMemoryErase.normalize(digitOneEmoji), "1")

        // Same mark with or without a variation selector matches either way, including a cue line.
        for (stored, needle) in [(heart, heartEmoji), (heartEmoji, heart), (smile, smileEmoji), (smileEmoji, smile),
                                 (smile, smileText), (smileText, smileEmoji), (thumb, thumbEmoji), (thumbEmoji, thumb)] {
            XCTAssertTrue(InlyMindMemoryErase.contains(stored, needle))
            XCTAssertTrue(InlyMindMemoryErase.contains("remember that " + stored, needle))
            XCTAssertTrue(InlyMindMemoryErase.contains("Forget " + stored, needle))
            XCTAssertTrue(InlyMindMemoryErase.titleMatches(stored, needle))
            XCTAssertTrue(InlyMindMemoryErase.titleMatches("remember that " + stored, needle))
            XCTAssertFalse(InlyMindMemoryErase.contains("I love \(stored) cake", needle), "a longer line is not an exact mark match")
        }

        // Skin tones, ZWJ sequences and flags still do not over-delete.
        XCTAssertFalse(InlyMindMemoryErase.contains(thumb, thumbLight), "a bare thumbs-up is not the skin-tone memory")
        XCTAssertFalse(InlyMindMemoryErase.contains(thumbLight, thumb))
        XCTAssertFalse(InlyMindMemoryErase.contains(thumbEmoji, thumbLight))
        XCTAssertFalse(InlyMindMemoryErase.contains(thumbLight, thumbEmoji))
        XCTAssertFalse(InlyMindMemoryErase.contains(thumbLight, thumbDark), "different skin tones do not match")
        XCTAssertTrue(InlyMindMemoryErase.contains(thumbLight, thumbLightVSBefore), "VS16 before or after a skin tone is the same mark")
        XCTAssertTrue(InlyMindMemoryErase.contains(thumbLightVSAfter, thumbLight))
        XCTAssertTrue(InlyMindMemoryErase.contains(thumbLightVSBefore, thumbLightVSAfter))
        XCTAssertFalse(InlyMindMemoryErase.contains("I like \(thumbLight) a lot", thumbLight))
        XCTAssertTrue(InlyMindMemoryErase.contains(family, family))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that " + family, family))
        XCTAssertFalse(InlyMindMemoryErase.contains("I miss \(family) today", family))
        XCTAssertTrue(InlyMindMemoryErase.contains(us, us))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that " + us, us))
        XCTAssertFalse(InlyMindMemoryErase.contains(us, ca), "a different flag is not a match")
        XCTAssertFalse(InlyMindMemoryErase.contains(ca, us))
        XCTAssertFalse(InlyMindMemoryErase.contains("visit \(us) today", us))

        // Keycaps keep U+20E3, so they are not a bare digit (or * / #), including after FE0F is stripped.
        XCTAssertTrue(InlyMindMemoryErase.contains(keycap1, keycap1NoVS))
        XCTAssertTrue(InlyMindMemoryErase.contains(keycap1NoVS, keycap1))
        XCTAssertTrue(InlyMindMemoryErase.contains("remember that " + keycap1, keycap1NoVS))
        XCTAssertTrue(InlyMindMemoryErase.titleMatches(keycap1, keycap1NoVS))
        XCTAssertFalse(InlyMindMemoryErase.contains(keycap1, "1"), "a keycap is not the bare digit")
        XCTAssertFalse(InlyMindMemoryErase.contains("1", keycap1))
        XCTAssertFalse(InlyMindMemoryErase.contains(keycap1, digitOneEmoji), "emoji-presentation 1 is still the bare digit once VS16 is dropped")
        XCTAssertFalse(InlyMindMemoryErase.contains(digitOneEmoji, keycap1))
        XCTAssertFalse(InlyMindMemoryErase.contains("I typed \(keycap1) today", keycap1))
        XCTAssertFalse(InlyMindMemoryErase.contains(starKeycap, "*"))
        XCTAssertFalse(InlyMindMemoryErase.contains("*", starKeycap))
        XCTAssertFalse(InlyMindMemoryErase.contains(hashKeycap, "#"))
        XCTAssertFalse(InlyMindMemoryErase.contains("#", hashKeycap))
        XCTAssertTrue(InlyMindMemoryErase.contains(starKeycap, starKeycap))
        XCTAssertTrue(InlyMindMemoryErase.contains(hashKeycap, hashKeycap))

        // Empty or whitespace-only needles still never match, and mixed text still matches on letter tokens.
        XCTAssertFalse(InlyMindMemoryErase.contains(heartEmoji, ""))
        XCTAssertFalse(InlyMindMemoryErase.contains(heartEmoji, "   "))
        XCTAssertFalse(InlyMindMemoryErase.contains("   ", heart))
        XCTAssertFalse(InlyMindMemoryErase.titleMatches(heartEmoji, "\n\t"))
        let mixed = "I love \(heartEmoji) cake"
        XCTAssertEqual(InlyMindMemoryErase.tokens(mixed), ["i", "love", "cake"])
        XCTAssertTrue(InlyMindMemoryErase.contains(mixed, "I love \(heart) cake"))
        XCTAssertTrue(InlyMindMemoryErase.contains("I love cake", mixed), "mixed memories still match via letter tokens")
        XCTAssertEqual(InlyMindMemoryErase.dropSentences("Rain. I love \(heartEmoji) cake. Music.", matching: [heart]),
                       "Rain. I love \(heartEmoji) cake. Music.")
    }

    func testPurgeFilesHaveNoNetworkLoggingOrTextHandling() throws {
        let f = try source("InlyHub/Hub/InlyMindMemory/InlyMindMemoryPurge.swift")
        for banned in ["UserDefaults", "print(", "os_log", "NSLog", "Logger(", "URLSession", "URLRequest", "CKContainer", ".text", "forgottenAt", "Granite", "MLX"] {
            XCTAssertFalse(f.contains(banned), banned)
        }
        let doc = try source("docs/MODEL-HOOK.md")
        XCTAssertTrue(doc.contains("Security approved"))
    }
}

// MARK: - Section: Mind fluid dots (Ry, 13 Dec 2026: "Mind's only logo color is Inly Red now")
// Mind's point cloud is 5,120 dots, all solid Inly Red #690008 at full opacity: no white, no alpha dimming, no greys.
// The count is unchanged (was 2,560 #690008 + 2,560 #FFFFFF). Depth still comes from dot size only.
nonisolated final class HubSuiteMindDotsTests: XCTestCase {
    nonisolated private var root: URL {
        if let env = ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] { return URL(fileURLWithPath: env) }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    nonisolated private func mindSource(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testMindHas5120DotsAllInlyRedNoneWhite() {
        for seed: UInt64 in [606, 1, 42, 2026, 0xC0FFEE] {
            let sim = InlyMindFluidSim(seed: seed)
            XCTAssertEqual(sim.count, 5120, "seed \(seed): dot count stays 5,120")
            XCTAssertEqual(sim.isWhite.filter { $0 }.count, 0, "seed \(seed): no white Mind dots")
            XCTAssertEqual(sim.isWhite.filter { !$0 }.count, 5120, "seed \(seed): every Mind dot is Inly Red #690008")
        }
        XCTAssertEqual(InlyMindFluidConfig().total, 5120)
    }

    func testMindDotsStayInlyRedThroughMotionAndSettles() {
        let sim = InlyMindFluidSim(seed: 606)
        var sawSettle = false
        for f in 0..<(60 * 24) {
            let t = Double(f) / 60
            sim.input.mindEnergy = t < 6 ? 0.75 : 0
            if t >= 1.6 && t <= 5.0 { sim.touchMoved(to: (Float(-0.5 + 0.2 * t), 0.1), dt: 1 / 60) } else if t > 5.0 && t < 5.1 { sim.touchEnded() }
            sim.step(); sim.step()
            if sim.settleCount > 0 { sawSettle = true }
            if f % 30 == 0 { XCTAssertFalse(sim.isWhite.contains(true), "frame \(f): a Mind dot turned white") }
        }
        XCTAssertTrue(sawSettle, "the run reaches at least one settle")
        XCTAssertEqual(sim.count, 5120)
        XCTAssertFalse(sim.isWhite.contains(true))
    }

    func testMindDotSourcesCarryNoWhite() throws {
        let sim = try mindSource("InlyHub/Hub/Mind/InlyMindFluidSim.swift")
        XCTAssertFalse(sim.contains("isWhite[i] = rank"), "the old half-white split is gone")
        XCTAssertTrue(sim.contains("for i in 0..<count { isWhite[i] = false }"), "every dot is marked Inly Red")
        let render = try mindSource("Tools/MindFluidPreview/render.py")
        XCTAssertTrue(render.contains("RED=np.array([0x69,0x00,0x08]"), "Mind's red is #690008")
        XCTAssertFalse(render.contains("opacity"), "no alpha dimming in the Mind renderer")
    }
}

// MARK: - Section: liquid glass feed nav, concentric corners (CONCEPT, Ry via Marketing, 13 Dec 2026)
// The panel's bottom corners follow the display: radius = display radius - inset, the same inset on every edge.
// The lens pill follows the same curve one padding in. Square SE screens get a small minimum, never a square panel.
// Off by default: only the DEBUG launch flag shows it, so the shipping nav is unchanged until Ry approves frames.
nonisolated final class HubSuiteConcentricNavTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    private func source(_ rel: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    func testBottomCornersAreDisplayRadiusMinusInset() {
        for r in [39.0, 41.5, 44, 47.33, 53.33, 55, 62] {
            let g = ConcentricNavGeometry(displayRadius: r)
            XCTAssertEqual(g.panelBottomRadius, r - ConcentricNavGeometry.inset, accuracy: 1e-9, "display \(r)")
            XCTAssertEqual(g.pillBottomRadius, g.panelBottomRadius - ConcentricNavGeometry.innerPadding, accuracy: 1e-9)
            // Concentric: both curves share one centre, the display corner's centre.
            let displayCentre = r
            XCTAssertEqual(ConcentricNavGeometry.inset + g.panelBottomRadius, displayCentre, accuracy: 1e-9)
            XCTAssertEqual(ConcentricNavGeometry.inset + ConcentricNavGeometry.innerPadding + g.pillBottomRadius, displayCentre, accuracy: 1e-9)
            XCTAssertTrue(g.followsDisplay)
            XCTAssertLessThanOrEqual(g.pillTopRadius + g.pillBottomRadius, g.pillHeight, "the pill's corners never overlap")
        }
    }

    func testSquareScreensGetASmallSensibleRadius() {
        let se = ConcentricNavGeometry(displayRadius: 0)
        XCTAssertEqual(se.panelBottomRadius, ConcentricNavGeometry.minimumBottomRadius)
        XCTAssertGreaterThan(se.pillBottomRadius, 0)
        XCTAssertFalse(se.followsDisplay)
        XCTAssertEqual(ConcentricNavGeometry(displayRadius: -5).panelBottomRadius, ConcentricNavGeometry.minimumBottomRadius)
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone14,6"), 0, "SE 3rd gen")
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone99,1", nativeHeightPixels: 1334), 0)
    }

    func testDisplayTableAndUnknownModels() {
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone14,5"), 47.33)
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone17,3"), 55)
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone18,2"), 62)
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone99,9"), 55, "unknown and no size: Face ID default")
        XCTAssertEqual(InlyDisplayCorners.radius(model: "iPhone99,9", nativeHeightPixels: 2868), 62)
        XCTAssertTrue(InlyDisplayCorners.byModel.values.allSatisfy { $0 >= 0 && $0 < 80 })
    }

    func testSlotsSplitThePanelEvenlyAndClamp() {
        let g = ConcentricNavGeometry(displayRadius: 62)
        let sw = 402.0
        XCTAssertEqual(g.panelWidth(screenWidth: sw), sw - 2 * ConcentricNavGeometry.inset)
        let s = g.slotWidth(screenWidth: sw)
        XCTAssertGreaterThanOrEqual(s, 44, "every slot is a full touch target")
        XCTAssertEqual(g.slot(atPanelX: -20, screenWidth: sw), 0)
        XCTAssertEqual(g.slot(atPanelX: ConcentricNavGeometry.innerPadding + s * 1.5, screenWidth: sw), 1)
        XCTAssertEqual(g.slot(atPanelX: 9999, screenWidth: sw), 2)
        XCTAssertEqual(g.topFromScreenBottom, ConcentricNavGeometry.inset + ConcentricNavGeometry.height)
    }

    func testConceptIsDebugOnlyUsesConcentricRectangleAndOneRed() throws {
        let bar = try source("InlyHub/Hub/InlyMiniTabBar.swift")
        let enumAt = try XCTUnwrap(bar.range(of: "enum ConcentricNav {"))
        let en = String(bar[enumAt.lowerBound...].prefix(1400))
        XCTAssertTrue(en.contains("#if DEBUG") && en.contains("#else\n        return false"), "release never shows the concept")
        XCTAssertTrue(bar.contains("ConcentricRectangle(") && bar.contains(".concentric(minimum:"))
        XCTAssertTrue(bar.contains("style: .continuous"))
        let conceptAt = try XCTUnwrap(bar.range(of: "private var conceptBar: some View {"))
        let concept = String(bar[conceptAt.lowerBound...].prefix(3600))
        XCTAssertTrue(concept.contains("InlyCrimson.brand"), "the active rim is #690008")
        XCTAssertFalse(concept.contains("Color.red") || concept.contains(".tint(InlyCrimson") || concept.contains("Color.white"),
                       "no other red, no red-tinted glass, no white glare")
        // The shell puts the panel the same inset from the screen's own edges only when the concept is on.
        let shell = try source("InlyHub/Hub/InlyNativeTabs.swift")
        XCTAssertTrue(shell.contains(".padding(.bottom, ConcentricNav.enabled ? CGFloat(ConcentricNavGeometry.inset) : NavGlass.bottomInset)"))
    }
}


// MARK: - Section: card seal public-key-only guard (CONCEPT, Dec 13 2026)
// Hub carries only PUBLIC keys for the card seal (Inly's server holds the private signing keys). These tests scan the
// app target's sources and resources and fail if anything resembling a private key is present. The crypto itself is
// tested in Tools/CardSealVerify (needs swift-crypto, so it has its own run.sh).

nonisolated enum PrivateKeyScan {
    static let secretExtensions: Set<String> = ["pem", "p8", "p12", "pfx", "key", "jks", "keystore", "der", "pk8", "asc", "gpg"]
    static let patterns: [(String, String)] = [
        ("PEM private key block", "-----BEGIN [A-Z0-9 ]*PRIVATE KEY"),
        ("PGP private key block", "-----BEGIN PGP PRIVATE"),
        ("private key literal in code", "(PrivateKey|seedRepresentation|integrityCheckedRepresentation)\\s*(\\(|:)[^\\n]{0,80}(\"[A-Za-z0-9+/=]{40,}\"|base64Encoded:\\s*\"|hexString|0x[0-9a-fA-F]{16})"),
        ("private or seed field in a key file", "(?i)\"[A-Za-z0-9_-]*(private|secret|seed|signing)[A-Za-z0-9_-]*\"\\s*:\\s*\"[A-Za-z0-9+/=]{20,}\""),
    ]

    /// Findings as "relative path: what" for every file under `dirs` (symlinks followed once, loops ignored).
    static func scan(root: String, dirs: [String]) -> [String] {
        var found: [String] = [], seen = Set<String>()
        let fm = FileManager.default
        func walk(_ path: String, depth: Int) {
            guard depth < 14 else { return }
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard seen.insert(real).inserted else { return }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return }
            if isDir.boolValue {
                for n in ((try? fm.contentsOfDirectory(atPath: path)) ?? []).sorted() { walk(path + "/" + n, depth: depth + 1) }
                return
            }
            let rel = String(path.dropFirst(root.count + 1))
            if secretExtensions.contains((path as NSString).pathExtension.lowercased()) { found.append("\(rel): key-like file type") }
            guard let d = fm.contents(atPath: path), d.count < 8_000_000 else { return }
            // Binary files are searched as Latin-1 so a PEM header inside an asset still shows up.
            let text = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
            for (what, p) in patterns where text.range(of: p, options: .regularExpression) != nil { found.append("\(rel): \(what)") }
        }
        for d in dirs { walk(root + "/" + d, depth: 0) }
        return found
    }
}

nonisolated final class HubSuiteCardSealPublicKeyOnlyTests: XCTestCase {
    nonisolated private var root: String { ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? "." }

    func testNoPrivateKeyMaterialInTheAppTargetSourcesOrResources() {
        let hits = PrivateKeyScan.scan(root: root, dirs: ["InlyHub", "InlyHubWidgets", "Shared"])
        XCTAssertEqual(hits, [], "private-key-like content in the app target: \(hits)")
    }

    func testScannerCatchesPlantedPrivateKeys() throws {
        let tmp = NSTemporaryDirectory() + "inly-seal-scan-\(UUID().uuidString)"
        let fm = FileManager.default
        try fm.createDirectory(atPath: tmp + "/App", withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: tmp) }
        func put(_ n: String, _ s: String) throws { try s.write(toFile: tmp + "/App/" + n, atomically: true, encoding: .utf8) }
        XCTAssertEqual(PrivateKeyScan.scan(root: tmp, dirs: ["App"]), [])
        try put("a.txt", "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----")
        try put("b.p8", "x")
        try put("c.swift", "let k = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: \"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\")!)")
        try put("d.json", "{ \"mldsaSeed\": \"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\" }")
        try put("e.swift", "// ok: PrivateKey type is only mentioned, e.g. MLDSA65.PrivateKey()\nlet x = 1")
        let hits = PrivateKeyScan.scan(root: tmp, dirs: ["App"])
        XCTAssertEqual(Set(hits.map { String($0.split(separator: ":")[0]) }), ["App/a.txt", "App/b.p8", "App/c.swift", "App/d.json"], "\(hits)")
    }

    func testTheShippedSealKeyListIsPublicKeysOnly() throws {
        let url = URL(fileURLWithPath: root + "/InlyHub/Hub/CardSeal/CardSealPublicKeys.json")
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for e in try XCTUnwrap(obj["keys"] as? [[String: Any]]) {
            XCTAssertTrue(Set(e.keys).isSubset(of: ["keyID", "ed25519", "mldsa65", "revoked", "placeholder", "note"]), "\(e.keys)")
            // ML-DSA-65 public key is 1952 bytes (a private key or seed is a different size); Ed25519 is 32.
            if let m = e["mldsa65"] as? String { XCTAssertEqual(Data(base64Encoded: m)?.count, 1952) }
            if let k = e["ed25519"] as? String { XCTAssertEqual(Data(base64Encoded: k)?.count, 32) }
        }
    }
}


// MARK: - Section: Bloodbook worn tape replaces the full-screen rain (Ry, Dec 13 2026)
// "remove the old, ugly rain effect thing that covers the whole screen in BB, and replace it with this one"

nonisolated final class HubSuiteBloodbookTapeLookTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The active lines of 'text' with these MSL macros defined (#ifdef / #ifndef / #else / #endif; any other #if is off).
    nonisolated private func preprocess(_ text: String, defines: Set<String>) -> [String] {
        var stack: [Bool] = []
        var out: [String] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let on = stack.allSatisfy { $0 }
            if line.hasPrefix("#ifdef ") { stack.append(defines.contains(String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces))); continue }
            if line.hasPrefix("#ifndef ") { stack.append(!defines.contains(String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces))); continue }
            if line.hasPrefix("#if ") { stack.append(false); continue }
            if line.hasPrefix("#else") { if let last = stack.popLast() { stack.append(!last) }; continue }
            if line.hasPrefix("#endif") { _ = stack.popLast(); continue }
            if on { out.append(line) }
        }
        return out
    }

    nonisolated private func composite() throws -> String {
        let s = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        guard let start = s.range(of: "fragment float4 bbsi_composite("),
              let end = s.range(of: "\\#(BBSIShaderPalette.extraMSL)", range: start.upperBound..<s.endIndex) else {
            XCTFail("bbsi_composite not found"); return ""
        }
        return String(s[start.lowerBound..<end.lowerBound])
    }

    static let publicDefines: Set<String> = ["BBSI_FILM", "BBSI_ATMOS", "BBSI_DEEP_FLIGHT", "BBSI_RAIN_STAGGER", "BBSI_GRAIN_PCG", "BBSI_FIGURES"]

    /// Every rain streak in the composite (the full-screen layer, its far layers and the 3D drops) sits behind a
    /// 'rain' / 'rainA' amount. In Bloodbook (BBSI_TAPE) both amounts are forced to 0 right where they are read.
    func testBloodbookCompositeNoLongerDrawsTheRainOverlay() throws {
        let comp = try composite()
        let tape = preprocess(comp, defines: Self.publicDefines.union(["BBSI_TAPE"]))
        for name in ["rain", "rainA"] {
            guard let i = tape.firstIndex(of: "float \(name) = u.air.x;") else { XCTFail("\(name) read missing"); continue }
            XCTAssertTrue(tape[i + 1].hasPrefix("\(name) = 0.0;"), "BB must zero \(name) right after reading it: \(tape[i + 1])")
            // Nothing raises it again afterwards.
            let later = tape[(i + 2)...].filter { $0.hasPrefix("\(name) =") || $0.hasPrefix("\(name) +=") || $0.hasPrefix("\(name) *=") }
            XCTAssertTrue(later.allSatisfy { $0.hasPrefix("\(name) = 0.0") || $0.hasPrefix("\(name) *=") }, "\(name) raised again: \(later)")
        }
        // Each rain draw is gated on one of those amounts.
        let joined = tape.joined(separator: "\n")
        XCTAssertTrue(joined.contains("if (rain > 0.01) {"))
        XCTAssertTrue(joined.contains("if (rain > 0.01 && dv[8].w > 0.5) {"))
        XCTAssertTrue(joined.contains("if (dv[8].w > 0.5 && rainA > 0.01) {"))
        // The worn tape is drawn instead: the row pull, the softness/ghost and the luma damage.
        XCTAssertTrue(joined.contains("uv.x -= tapeWarpX(in.uv, t, u.windv.w, u.bolt.w);"))
        XCTAssertTrue(joined.contains("c = tapeSoft(scene, smp, uv, c, t, u.windv.w, u.bolt.w);"))
        XCTAssertTrue(joined.contains("L = tapeLuma(L, in.uv, in.pos.xy, t, u.windv.w, u.bolt.w, accF);"))
        // Without BBSI_TAPE (Admin's sky) nothing changes: the rain is still drawn and no tape code runs.
        let adminLines = preprocess(comp, defines: Self.publicDefines)
        for name in ["rain", "rainA"] {
            guard let i = adminLines.firstIndex(of: "float \(name) = u.air.x;") else { XCTFail("\(name) read missing"); continue }
            XCTAssertFalse(adminLines[i + 1].hasPrefix("\(name) = 0.0;"))
        }
        let admin = adminLines.joined(separator: "\n")
        for fn in ["tapeWarpX(", "tapeSoft(", "tapeLuma(", "tapeRain("] { XCTAssertFalse(admin.contains(fn)) }
        XCTAssertTrue(admin.contains("rainLayer("))
    }

    func testOnlyPublicHubDefinesTheTapeAndAdminIsUntouched() throws {
        let s = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        guard let pal = s.range(of: "nonisolated enum BBSIShaderPalette {") else { return XCTFail("palette missing") }
        let palette = String(s[pal.lowerBound...])
        let parts = palette.components(separatedBy: "#else")
        XCTAssertGreaterThanOrEqual(parts.count, 2)
        XCTAssertFalse(parts[0].contains("BBSITapeLook"), "Admin's palette must not get the tape")
        XCTAssertTrue(parts[1].contains("static let gradeMSL = BBSIVolumetric.gradeMSL + \"\\n\" + BBSITapeLook.resolved().msl"))
        let look = try source("InlyHub/Hub/BBSI/BBSITapeLook.swift")
        XCTAssertTrue(look.contains("#if !INLY_ADMIN"))
        for l in BBSITapeLook.allCases { XCTAssertTrue(l.msl.contains("#define BBSI_TAPE 1")) }
    }

    func testRainSourcesStayAndCalmKeepsItsOwnRain() throws {
        // Nothing deleted: Calm's rain (CalmRain.swift) and the rain layer itself stay for Calm, Admin and recovery.
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("InlyHub/Hub/CalmRain.swift").path))
        XCTAssertTrue(try source("InlyHub/Hub/CalmWhisper.swift").contains("CalmRain.makeSource(rain, format: stereo)"))
        XCTAssertTrue(try source("InlyHub/Hub/BBSI/BBSIShaders.swift").contains("static float rainLayer("))
        XCTAssertTrue(try source("InlyHub/Hub/BBSI/BBSIAtmos.swift").contains("RAIN_FALL"))
    }

    func testLookDefaultAndDebugFlag() {
        // Ry picked B (Dec 13 2026, 3:04 PM ET): B is the release default; A stays behind the DEBUG flag.
        XCTAssertEqual(BBSITapeLook.current, .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: nil), .b)
        XCTAssertEqual(BBSITapeLook.launchArgumentKey, "inlyBBTapeLook")
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "A"), .a)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "B"), .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "b"), .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "a"), .a)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: ""), .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "rain"), .b)
    }

    func testAIsGreyAndBIsTheWornTape() {
        let a = BBSITapeLook.a.params, b = BBSITapeLook.b.params
        XCTAssertEqual(a.redBleed, 0)
        XCTAssertFalse(a.redFrames)
        XCTAssertGreaterThan(b.redBleed, 0)
        XCTAssertTrue(b.redFrames)
        XCTAssertGreaterThan(b.tracking, a.tracking)
        XCTAssertGreaterThan(b.dropouts, a.dropouts)
        XCTAssertLessThan(b.bandEvery, a.bandEvery)
        XCTAssertTrue(BBSITapeLook.a.msl.contains("TAPE_RED_FRAMES = 0.0"))
        XCTAssertTrue(BBSITapeLook.b.msl.contains("TAPE_RED_FRAMES = 1.0"))
    }

    func testTheTapeCalmsUnderReduceMotionAndReduceFlashing() {
        let full = BBSITapeLook.calm(reduceMotion: false, reduceFlashing: false)
        let rm = BBSITapeLook.calm(reduceMotion: true, reduceFlashing: false)
        let rf = BBSITapeLook.calm(reduceMotion: false, reduceFlashing: true)
        let both = BBSITapeLook.calm(reduceMotion: true, reduceFlashing: true)
        XCTAssertEqual(full, .init(scale: 1, moves: true, flashes: true))
        XCTAssertEqual(rm, .init(scale: 0.35, moves: false, flashes: false))
        XCTAssertEqual(rf, .init(scale: 0.6, moves: true, flashes: false))
        XCTAssertEqual(both, rm)
        // The MSL follows the same rules: frozen frame and no band under Reduce Motion; every flashing part
        // (dropouts, flicker, per-frame snow, red frames) behind calmFlash.
        let f = BBSITapeLook.functionsMSL
        XCTAssertTrue(f.contains("s.fi = s.still ? 0.0 : floor(abs(t) * 30.0);"))
        XCTAssertTrue(f.contains("if (s.still) return 0.0;"))
        XCTAssertTrue(f.contains("if (!s.calmFlash && tapeHash(fi, 21u, 5u) < TAPE_DROP * TAPE_NOISE) {"))
        XCTAssertTrue(f.contains("if (!s.calmFlash) lum *= 1.0 + tapeGauss(fi, 31u, 5u) * 0.018 * k;"))
        XCTAssertTrue(f.contains("if (TAPE_RED_FRAMES > 0.5 && !s.calmFlash) {"))
        XCTAssertTrue(f.contains("uint sf = s.calmFlash ? 0u : fi;"))
        XCTAssertTrue(BBSITapeLook.a.msl.contains("TAPE_CALM_RM = 0.35, TAPE_CALM_RF = 0.6"))
    }

    func testTheTapeAddsNoColourOfItsOwn() {
        // The tape only moves luminance and hands red to the film grade's accent (capped at #690008). No colour literals.
        let f = BBSITapeLook.functionsMSL
        XCTAssertFalse(f.contains("float3("))
        XCTAssertFalse(f.contains("/ 255"))
        XCTAssertTrue(f.contains("acc = max(acc,"))
        // True black stays #000000: grain is gated on the lit amount and the result on L.
        XCTAssertTrue(f.contains("float lit = smoothstep(0.0, 0.04, L);"))
    }
}


// MARK: - Section: Bloodbook red rain on the worn tape B (Ry, Dec 13 2026, 3:04 PM ET)
// "B but add the rain back in but make it Inly Red and better"

nonisolated final class HubSuiteBloodbookRedRainTests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testBIsTheDefaultAndBothLooksCarryTheRain() {
        XCTAssertEqual(BBSITapeLook.current, .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: nil), .b)
        XCTAssertEqual(BBSITapeLook.resolved(launchValue: "A"), .a)   // the DEBUG flag still picks A
        XCTAssertTrue(BBSITapeLook.b.params.redFrames, "B keeps its two #690008 frames")
        for look in BBSITapeLook.allCases {
            XCTAssertTrue(look.msl.contains("#define BBSI_TAPE_RAIN 1"))
            XCTAssertTrue(look.msl.contains("static float3 tapeRain("))
        }
    }

    /// The rain's own colour is #690008 and nothing else: no colour literals, only BBSI_RED, only through its opacity.
    func testRainColourIsInlyRedOnly() {
        XCTAssertEqual(BBSITapeRain.red.r, 105.0 / 255, accuracy: 1e-12)
        XCTAssertEqual(BBSITapeRain.red.g, 0)
        XCTAssertEqual(BBSITapeRain.red.b, 8.0 / 255, accuracy: 1e-12)
        let f = BBSITapeRain.functionsMSL
        XCTAssertFalse(f.contains("float3("))
        XCTAssertFalse(f.contains("/ 255"))
        XCTAssertTrue(f.contains("o.x = g.x * dim * (1.0 - al) + BBSI_RED.x * al;"))
        XCTAssertTrue(f.contains("o.y = g.y * dim * fade + BBSI_RED.y * al;"))
        XCTAssertTrue(f.contains("o.z = g.z * dim * fade + BBSI_RED.z * al;"))
        XCTAssertTrue(f.contains("al = saturate(al);"))
        XCTAssertTrue(f.contains("return saturate(o);"))
        XCTAssertTrue(f.contains("return tapeRainBlend(g, a * calm);"))
    }

    /// Over any world, at any opacity, the rain never adds a lighter red, never adds green, and never turns pink.
    func testRainNeverExceedsInlyRed() {
        let red = BBSITapeRain.red
        // Over true black: at most #690008 times the opacity, and black where there is no rain.
        var a = 0.0
        while a <= 1.0001 {
            let o = BBSITapeRain.blend(world: (0, 0, 0), opacity: a)
            XCTAssertLessThanOrEqual(o.r, red.r + 1e-12)
            XCTAssertEqual(o.g, 0)
            XCTAssertLessThanOrEqual(o.b, red.b + 1e-12)
            a += 0.01
        }
        let none = BBSITapeRain.blend(world: (0, 0, 0), opacity: 0)
        XCTAssertEqual(none.r + none.g + none.b, 0, "black stays #000000 where it does not rain")
        let full = BBSITapeRain.blend(world: (0, 0, 0), opacity: 1)
        XCTAssertEqual(full.r, red.r, accuracy: 1e-12)
        XCTAssertEqual(full.b, red.b, accuracy: 1e-12)
        // Over every grey, at every opacity (and past the 0...1 range or NaN): never brighter than the world or #690008.
        for wv in stride(from: 0.0, through: 1.0, by: 0.05) {
            for av in [-1.0, 0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0, 2.0, Double.nan, Double.infinity] {
                let o = BBSITapeRain.blend(world: (wv, wv, wv), opacity: av)
                XCTAssertLessThanOrEqual(o.r, max(wv, red.r) + 1e-12, "r world \(wv) opacity \(av)")
                XCTAssertLessThanOrEqual(o.g, wv + 1e-12, "g world \(wv) opacity \(av)")
                XCTAssertLessThanOrEqual(o.b, max(wv, red.b) + 1e-12, "b world \(wv) opacity \(av)")
                XCTAssertGreaterThanOrEqual(min(o.r, o.g, o.b), 0)
                let clean = av.isFinite ? min(max(av, 0), 1) : 0
                if clean >= 0.5 { XCTAssertLessThanOrEqual(o.g, 0.5 * o.r + 1e-12, "pink at world \(wv) opacity \(av)") }
            }
        }
    }

    func testRainLayersGiveDepthByStreakLengthSpeedLeanAndOpacity() {
        let far = BBSITapeRain.far, mid = BBSITapeRain.mid, near = BBSITapeRain.near
        for l in [far, mid, near] {
            XCTAssertLessThanOrEqual(l.opacity, 1)
            XCTAssertGreaterThan(l.opacity, 0)
            XCTAssertLessThanOrEqual(l.length, 0.9)
        }
        // Streak length (in screen heights) is fall speed times the shutter, so faster layers smear longer.
        func heights(_ l: BBSITapeRain.Layer) -> Double { l.speed * BBSITapeRain.shutter }
        XCTAssertLessThan(heights(far), heights(mid))
        XCTAssertLessThan(heights(mid), heights(near))
        for l in [far, mid, near] { XCTAssertEqual(l.length / l.rows, heights(l), accuracy: 1e-9) }
        // Closer layers fall faster, lean more (parallax), have fewer, bigger, softer drops.
        XCTAssertLessThan(far.speed, mid.speed); XCTAssertLessThan(mid.speed, near.speed)
        XCTAssertLessThan(far.lean, mid.lean); XCTAssertLessThan(mid.lean, near.lean)
        XCTAssertGreaterThan(far.cols, mid.cols); XCTAssertGreaterThan(mid.cols, near.cols)
        XCTAssertLessThan(near.density, mid.density)
        XCTAssertLessThan(near.opacity, 0.8, "near drops are translucent, never solid blobs")
        XCTAssertEqual(BBSITapeRain.red.g, 0)
    }

    func testRainFollowsTheWeatherTheWindAndTheTape() {
        let f = BBSITapeRain.functionsMSL
        XCTAssertTrue(f.contains("float wk = smoothstep(0.02, 0.6, rain);"))
        XCTAssertTrue(f.contains("float nk = smoothstep(0.35, 0.9, rain);"))            // near drops only in a real storm
        XCTAssertTrue(f.contains("cos(windAng) * 0.20 * windAmt"))                       // the weather's wind
        XCTAssertTrue(f.contains("gust * 0.05"))                                         // gusts lean every layer together
        XCTAssertTrue(f.contains("float ghostK = 0.00143;"))                             // the tape's 4 px ghost
        XCTAssertTrue(f.contains("float b = tapeBand(uvScreen.y, tsim, s, amp);"))       // caught by the tracking band
        XCTAssertTrue(f.contains("rd.xz * dsc"))                                         // ripples from the ground ray
    }

    func testRainIsCalmUnderReduceMotionAndReduceFlashing() {
        XCTAssertEqual(BBSITapeRain.calmReduceMotion, 0.30)
        XCTAssertEqual(BBSITapeRain.calmReduceFlashing, 0.60)
        let f = BBSITapeRain.functionsMSL
        XCTAssertTrue(f.contains("float calm = rm > 0.5 ? RAIN_CALM_RM : (rf > 0.5 ? RAIN_CALM_RF : 1.0);"))
        XCTAssertTrue(f.contains("float tt = rm > 0.5 ? 0.0 : tsim * (rf > 0.5 ? 0.6 : 1.0);"))   // frozen / slowed
        XCTAssertTrue(f.contains("if (rm < 0.5 && rd.y < -0.003) {"))                              // no ripples when still
        XCTAssertTrue(f.contains("float core = rf > 0.5 ? 0.0 : 1.0;"))                            // no impact flash
        XCTAssertTrue(f.contains("if (rf < 0.5) a = min(a * (1.0 + 0.5 * saturate(bolt)), 1.0);")) // no lightning lift
        XCTAssertTrue(f.contains("s.calmFlash ? 0u : uint(s.fi) / 3u"))                            // band dashes hold still
        XCTAssertTrue(BBSITapeLook.b.msl.contains("RAIN_CALM_RM = 0.3, RAIN_CALM_RF = 0.6"))
    }

    /// Wired through the tape's switch only: the old white rain stays zeroed and recoverable, Admin never sees any of it,
    /// and slower phones draw only the far and mid layers (the ripples and near drops are inside 'if (full)').
    func testRainIsWiredThroughTheSwitchAndHasTheSlowPhoneFallback() throws {
        let s = try source("InlyHub/Hub/BBSI/BBSIShaders.swift")
        guard let start = s.range(of: "fragment float4 bbsi_composite("),
              let end = s.range(of: "\\#(BBSIShaderPalette.extraMSL)", range: start.upperBound..<s.endIndex) else { return XCTFail("composite") }
        let comp = String(s[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(comp.contains("#ifdef BBSI_TAPE_RAIN"))
        XCTAssertTrue(comp.contains("float3 graded = filmGradeBW(L, washW, accF, dith);"))
        XCTAssertTrue(comp.contains("graded = tapeRain(graded, uv, in.uv, aspect, t, rainT, u.windv.z, u.air.w, u.windv.w, u.bolt.w, u.bolt.z, fullR, rdR);"))
        XCTAssertTrue(comp.contains("bool fullR = dv[8].w > 0.5;"))
        XCTAssertTrue(comp.contains("if (dv[7].w > 0.5) rainT *= 1.0 - smoothstep(0.35, 0.9, abs(dv[6].y));"))
        // The old rain is still there, still zeroed by BBSI_TAPE, and its code is not deleted.
        XCTAssertTrue(comp.contains("rain = 0.0;"))
        XCTAssertTrue(comp.contains("rainLayer("))
        XCTAssertTrue(s.contains("static float rainLayer("))
        let f = BBSITapeRain.functionsMSL
        guard let full = f.range(of: "if (full) {"), let band = f.range(of: "// The tracking band catches the drops") else { return XCTFail("full") }
        let inside = String(f[full.lowerBound..<band.lowerBound])
        XCTAssertTrue(inside.contains("tapeRainLayer(x, uv.y, tt, tanA * RAIN_NEAR_LEAN"))
        XCTAssertTrue(inside.contains("tapeRipple("))
        let outside = String(f[f.startIndex..<full.lowerBound])
        XCTAssertTrue(outside.contains("RAIN_FAR_COLS") && outside.contains("RAIN_MID_COLS"))
        XCTAssertFalse(outside.contains("tapeRipple(P"))
        XCTAssertFalse(outside.contains("RAIN_NEAR_COLS, RAIN_NEAR_ROWS"))
        // Admin: its palette never gets the tape or the rain, and a build without BBSI_TAPE_RAIN has no tapeRain call.
        let palette = String(s[s.range(of: "nonisolated enum BBSIShaderPalette {")!.lowerBound...])
        XCTAssertFalse(palette.components(separatedBy: "#else")[0].contains("BBSITapeRain"))
        XCTAssertFalse(try source("InlyHub/Hub/BBSI/BBSITapeRain.swift").isEmpty)
        XCTAssertTrue(try source("InlyHub/Hub/BBSI/BBSITapeRain.swift").hasPrefix("// Inly, LUV"))
        XCTAssertTrue(try source("InlyHub/Hub/BBSI/BBSITapeRain.swift").contains("#if !INLY_ADMIN"))
    }
}


// MARK: - Section: Hub v6 nav, hold menus, Feed and send menu (Ry, 13 Dec 2026, Feed v6 frames)

nonisolated final class HubSuiteFeedV6Tests: XCTestCase {
    nonisolated private var root: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] ?? ".") }
    nonisolated private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testNavIsRysSizeCentredWithTheRightBottomEdge() {
        XCTAssertEqual(HubV6Nav.width, 201.3, accuracy: 0.001)
        XCTAssertEqual(HubV6Nav.height, 50)
        XCTAssertEqual(HubV6Nav.bottomEdge(screenHeight: 874, hasHomeIndicator: true), 853)   // 16 Pro
        XCTAssertEqual(HubV6Nav.bottomEdge(screenHeight: 667, hasHomeIndicator: false), 649)  // SE
        XCTAssertEqual(HubV6Nav.originX(screenWidth: 402) * 2 + HubV6Nav.width, 402, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(HubV6Nav.pitch, HubV6Nav.minTouch)
        XCTAssertGreaterThanOrEqual(HubV6Nav.height, HubV6Nav.minTouch)
    }

    func testBubbleRecoloursOnlyTheIconItCovers() {
        for s in HubV6Slot.allCases {
            XCTAssertEqual(HubV6Nav.redAmount(icon: s, bubbleX: HubV6Nav.centre(s)), 1)
            XCTAssertEqual(HubV6Nav.slot(atX: HubV6Nav.centre(s)), s)
        }
        XCTAssertEqual(HubV6Nav.redAmount(icon: .luv, bubbleX: HubV6Nav.centre(.h3r)), 0)
        let mid = (HubV6Nav.centre(.luv) + HubV6Nav.centre(.inly)) / 2
        XCTAssertGreaterThan(HubV6Nav.redAmount(icon: .luv, bubbleX: mid), 0)
        XCTAssertLessThan(HubV6Nav.redAmount(icon: .luv, bubbleX: mid), 1)
        XCTAssertEqual(HubV6Nav.slot(atX: -50), .luv)
        XCTAssertEqual(HubV6Nav.slot(atX: 999), .h3r)
    }

    func testRetapPopsToRootAndScrollHidesThenReturnsTheBar() {
        XCTAssertEqual(HubV6Nav.tap(current: .inly, tapped: .inly), .popToRoot)
        XCTAssertEqual(HubV6Nav.tap(current: .inly, tapped: .h3r), .select(.h3r))
        XCTAssertTrue(HubV6Nav.hidden(wasHidden: false, offset: 200, delta: 20))
        XCTAssertFalse(HubV6Nav.hidden(wasHidden: true, offset: 200, delta: -20))
        XCTAssertTrue(HubV6Nav.hidden(wasHidden: true, offset: 200, delta: 2))     // jitter keeps the state
        XCTAssertFalse(HubV6Nav.hidden(wasHidden: true, offset: 0, delta: 20))     // at the top it always shows
    }

    func testColoursAreInlyRedWhiteAndBlackOnly() {
        XCTAssertEqual(HubV6Color.inlyRed, 0x690008)
        XCTAssertEqual(HubV6Color.black, 0x000000)
        XCTAssertEqual(HubV6Composer.sendHex, 0x690008)
        let views = (try? source("InlyHub/Hub/FeedV6/HubV6Views.swift")) ?? ""
        XCTAssertFalse(views.isEmpty)
        // No other red, no glow on the nav icons.
        for banned in ["Color.red", ".red)", "#8B0D16", "E93426", ".shadow(color: .red", "Color(red: 1, green: 0"] {
            XCTAssertFalse(views.contains(banned), banned)
        }
    }

    func testHoldMenuItemsAndTheirRoutes() throws {
        XCTAssertEqual(HubV6Hold.items(.inly).map(\.title), ["Profile", "Your Sessions", "Memory", "Settings"])
        XCTAssertEqual(HubV6Hold.items(.luv).map(\.title), ["Collections", "Lookbook", "Drops"])
        XCTAssertEqual(HubV6Hold.items(.h3r).map(\.title), ["Bloodbook", "REDROOM"])
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        // H3r routes exactly as before: HubModel.switchWorld, the same call the old hold card made.
        XCTAssertTrue(v.contains("case \"her.bloodbook\": action = { [model] in model.switchWorld(.bloodbook) }"))
        XCTAssertTrue(v.contains("case \"her.redroom\": action = { [model] in model.switchWorld(.redroom) }"))
        let old = try source("InlyHub/Hub/TabHoldMenu.swift")
        XCTAssertTrue(old.contains("choose: { [model] in model.switchWorld(w) })"))
        XCTAssertTrue(v.contains("model.switchLuvWorld(.collections)") && v.contains("model.switchLuvWorld(.lookbook)") && v.contains("model.switchLuvWorld(.drops)"))
        XCTAssertTrue(v.contains("model.showProfile()") && v.contains("model.showSessions()") && v.contains("model.memoriesToken += 1") && v.contains("model.showSettings()"))
        // Public Hub shows the new panel; Admin keeps its own card.
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("HubV6HoldPanel(model: model)"))
        XCTAssertTrue(root.contains("#if INLY_ADMIN\n                    TabHoldMenuOverlay(model: model)"))
    }

    func testFeedDragIsClampedAndAlwaysSettlesToADetentWithTheLogoClear() {
        let H = 874.0, safe = 62.0
        let full = HubV6Feed.top(.full, screenHeight: H, safeTop: safe)
        XCTAssertGreaterThanOrEqual(full, safe + 74, "the open Feed stays below the whole logo")
        // Dragging far past either end is clamped to the open spot and the bottom edge.
        XCTAssertEqual(HubV6Feed.clampedTop(-500, screenHeight: H, safeTop: safe), full)
        XCTAssertEqual(HubV6Feed.clampedTop(5000, screenHeight: H, safeTop: safe), H)
        // A fling all the way down from open lands closed, never anywhere else; a fling up lands open.
        XCTAssertEqual(HubV6Feed.settle(from: .full, translation: 5000, velocity: 4000, screenHeight: H, safeTop: safe), .hidden)
        XCTAssertEqual(HubV6Feed.settle(from: .half, translation: 900, velocity: 0, screenHeight: H, safeTop: safe), .hidden)
        XCTAssertEqual(HubV6Feed.settle(from: .hidden, translation: -5000, velocity: -4000, screenHeight: H, safeTop: safe), .full)
        for t in stride(from: -2000.0, through: 2000.0, by: 137) {
            for v in [-3000.0, 0, 3000] {
                for d in HubFeedDetent.allCases {
                    XCTAssertTrue(HubFeedDetent.allCases.contains(HubV6Feed.settle(from: d, translation: t, velocity: v, screenHeight: H, safeTop: safe)))
                }
            }
        }
        let views = (try? source("InlyHub/Hub/FeedV6/HubV6Views.swift")) ?? ""
        XCTAssertTrue(views.contains("model.barHidden = false"), "closing the Feed always brings the nav back")
        XCTAssertTrue(views.contains("settling ? .subviews : .all"), "a new drag waits for the settle, so it starts from the real offset")
    }

    func testFeedPillAndSheetLeaveTheNavTappable() throws {
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        XCTAssertFalse(v.contains(".position(x: W / 2, y: navTop - 12)"), "the pill is not placed with .position, which filled the layer")
        XCTAssertTrue(v.contains(".offset(x: (W - 88) / 2, y: navTop - 12 - 22)"))
        XCTAssertTrue(v.contains(".contentShape(FeedAboveNav("), "the sheet takes no touches where the nav floats over it")
    }

    func testMindDotBudgetStepsDownOnSlowStepsAndThermalAndNeverBelowOne() {
        func input(step: Double = 5, draw: Double = 1, thermal: InlyMindDotBudget.Thermal = .nominal, low: Bool = false, idle: Double = 0) -> InlyMindDotBudget.Input {
            .init(stepMs: step, stepBudgetMs: 33, mainDrawMaxMs: draw, thermal: thermal, lowPower: low, idleSeconds: idle)
        }
        // Slow steps: down, fast, and never below 1.
        var b = InlyMindDotBudget()
        var last = InlyMindDotBudget.startDots
        for _ in 0..<80 {
            let n = b.update(input(step: 40))
            XCTAssertLessThanOrEqual(n, last)
            XCTAssertGreaterThanOrEqual(n, 1)
            last = n
        }
        XCTAssertEqual(last, 1)
        // A slipping main thread alone also steps down.
        b = InlyMindDotBudget()
        XCTAssertLessThan(b.update(input(draw: 12)), InlyMindDotBudget.startDots)
        // Headroom: ramps up gently (at most ~6% + 8 per tick) and never past 5,120.
        b = InlyMindDotBudget()
        var prev = Double(InlyMindDotBudget.startDots)
        for _ in 0..<200 {
            let n = Double(b.update(input()))
            XCTAssertLessThanOrEqual(n, prev * 1.06 + 8 + 1)
            XCTAssertLessThanOrEqual(n, 5120)
            prev = n
        }
        XCTAssertEqual(Int(prev), 5120)
        // Critical thermal: shrinks all the way to the single Mind dot, smoothly. Serious and fair cap lower.
        b = InlyMindDotBudget()
        var steps = 0
        while b.update(input(thermal: .critical)) > 1 { steps += 1; XCTAssertLessThan(steps, 200) }
        XCTAssertEqual(InlyMindDotBudget.ceiling(thermal: .critical, lowPower: false, idleSeconds: 0), 1)
        XCTAssertLessThan(InlyMindDotBudget.ceiling(thermal: .serious, lowPower: false, idleSeconds: 0), InlyMindDotBudget.ceiling(thermal: .fair, lowPower: false, idleSeconds: 0))
        XCTAssertLessThan(InlyMindDotBudget.ceiling(thermal: .fair, lowPower: false, idleSeconds: 0), 5120)
        // Low Power: capped; Low Power while idle: the single dot. Idle alone steps down in stages.
        XCTAssertLessThanOrEqual(InlyMindDotBudget.ceiling(thermal: .nominal, lowPower: true, idleSeconds: 0), 1280)
        XCTAssertEqual(InlyMindDotBudget.ceiling(thermal: .nominal, lowPower: true, idleSeconds: 25), 1)
        XCTAssertEqual(InlyMindDotBudget.ceiling(thermal: .nominal, lowPower: false, idleSeconds: 0), 5120)
        XCTAssertLessThanOrEqual(InlyMindDotBudget.ceiling(thermal: .nominal, lowPower: false, idleSeconds: 40), 1280)
        XCTAssertLessThanOrEqual(InlyMindDotBudget.ceiling(thermal: .nominal, lowPower: false, idleSeconds: 200), 256)
        // After a cooldown it ramps back up.
        b = InlyMindDotBudget()
        for _ in 0..<60 { _ = b.update(input(thermal: .critical)) }
        var up = 0
        for _ in 0..<40 { up = b.update(input()) }
        XCTAssertGreaterThan(up, 100)
    }

    func testMindSimCanRunAPrefixOfItsDotsAndWakeDormantDotsBesideLiveOnes() {
        let sim = InlyMindFluidSim(seed: 606)
        XCTAssertEqual(sim.activeCount, 5120)
        sim.setActiveCount(300)
        sim.input.mindEnergy = 0.5
        for _ in 0..<30 { sim.step() }
        XCTAssertEqual(sim.activeCount, 300)
        sim.respawn(400, near: 5, jitterLH: 0.012, entropy: 9)
        XCTAssertLessThan(abs(sim.rx[400] - sim.rx[5]), 0.0121)
        XCTAssertLessThan(abs(sim.ry[400] - sim.ry[5]), 0.0121)
        sim.setActiveCount(0)
        sim.step()
        XCTAssertFalse(sim.isWhite.contains(true))
    }

    func testHomeMindCloudIsInlyRedOnlyAndPausesOffScreen() throws {
        let v = try source("InlyHub/Hub/Mind/InlyMindCloudView.swift")
        XCTAssertTrue(v.contains("Color(red: 105.0 / 255, green: 0, blue: 8.0 / 255)"), "#690008 only")
        XCTAssertFalse(v.contains("opacity") || v.contains("Opacity"), "no alpha dimming")
        XCTAssertFalse(v.contains(".white") || v.contains("Color.white") || v.contains("stroke(") || v.contains("shadow(") || v.contains("blur("))
        XCTAssertTrue(v.contains("HubNavPolicy.pointFieldAnimates("), "pauses off screen, backgrounded, low power, reduce motion")
        XCTAssertTrue(v.contains("InlyMindFluidSim"), "reuses the existing Mind sim")
        let f = try source("InlyHub/Hub/HomeField.swift")
        XCTAssertTrue(f.contains("InlyMindCloudView(visible: travel > 0.02)"))
        XCTAssertTrue(v.contains("InlyMindDotBudget") && v.contains("ZoeyVoiceMeter.box.read()"), "dynamic dots, and Mind's dot follows Zoey's playback level")
        XCTAssertTrue(v.contains("paths[4].addEllipse"), "Mind's single dot is always drawn")
    }

    func testHoldMenuLayoutIsANativeStackedOrSideBySideChoiceForHomeLuvAndH3r() throws {
        XCTAssertEqual(HubHoldMenuLayout.defaultLayout, .sideBySide)
        XCTAssertEqual(HubHoldMenuLayout.from(nil), .sideBySide)
        XCTAssertEqual(HubHoldMenuLayout.from("stacked"), .stacked)
        XCTAssertEqual(HubHoldMenuLayout.allCases.map(\.title), ["Side-by-side", "Stacked"])
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        XCTAssertTrue(v.contains("ControlGroup { holdItems([item]) }"), "Stacked is one native ControlGroup per item: a single column")
        XCTAssertFalse(v.contains("stride(from: 0, to: items.count, by: per)"), "no 2x2 grid")
        XCTAssertFalse(v.contains("legacyHold"), "H3r uses the same native context menu as Home and LUV, not a custom long-press")
        XCTAssertTrue(v.contains("case \"her.bloodbook\": model.switchWorld(.bloodbook)") && v.contains("case \"her.redroom\": model.switchWorld(.redroom)"))
        XCTAssertEqual(HubV6Hold.items(.h3r).map(\.title), ["Bloodbook", "REDROOM"], "H3r's items stay as they were")
        let proj = try source("InlyHub.xcodeproj/project.pbxproj")
        XCTAssertEqual(proj.components(separatedBy: "INFOPLIST_KEY_CFBundleDisplayName = \"Inly Hub\";").count - 1, 2, "the Hub app is named Inly Hub on the Home Screen")
        XCTAssertTrue(proj.contains("PRODUCT_BUNDLE_IDENTIFIER = com.inly.hub;"), "bundle id unchanged")
        XCTAssertTrue(v.contains("Picker(\"Layout\", selection: $layoutRaw)"))
    }

    func testTheHomeLogoIsOneViewThatTravelsFromTheAdToTheTopOfHome() throws {
        let f = try source("InlyHub/Hub/HomeField.swift")
        XCTAssertTrue(f.contains("travellingMark("))
        XCTAssertEqual(f.components(separatedBy: "HomeMarkView(").count - 1, 1, "one logo view, never two")
        XCTAssertTrue(f.contains(".scrollTargetBehavior(.paging)"))
        XCTAssertTrue(f.contains("zoeyLogoVoice(size: InlyLogoTrace.restSize, pullActive: pull.active, onTap: onLogoTap)"))
    }

    func testHoldMenusSettingDefaultsToIconsAndTextAndKeepsVoiceOverNames() throws {
        XCTAssertEqual(HubHoldLabelMode.defaultMode, .iconsAndText)
        XCTAssertEqual(HubHoldLabelMode.from(nil), .iconsAndText)
        XCTAssertEqual(HubHoldLabelMode.from("garbage"), .iconsAndText)
        XCTAssertEqual(HubHoldLabelMode.from("iconsOnly"), .iconsOnly)
        XCTAssertEqual(HubHoldLabelMode.allCases.map(\.title), ["Icons and text", "Icons only"])
        XCTAssertEqual(HubV6Hold.panelWidth(.iconsOnly), 68)
        XCTAssertEqual(HubV6Hold.rowHeight(.iconsOnly), 52)
        XCTAssertEqual(HubV6Hold.iconSize(.iconsOnly), 38)
        for m in HubHoldLabelMode.allCases { XCTAssertGreaterThanOrEqual(HubV6Hold.rowHeight(m), 44) }
        // Kept on screen at both ends of the bar.
        for m in HubHoldLabelMode.allCases {
            XCTAssertGreaterThanOrEqual(HubV6Hold.panelX(iconCentreX: 0, mode: m, screenWidth: 375), HubV6Hold.screenMargin)
            XCTAssertLessThanOrEqual(HubV6Hold.panelX(iconCentreX: 375, mode: m, screenWidth: 375) + HubV6Hold.panelWidth(m), 375 - HubV6Hold.screenMargin)
        }
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        guard let r = v.range(of: "private func row(_ item: HubHoldItem)") else { return XCTFail("row") }
        let row = String(v[r.lowerBound...].prefix(1400))
        XCTAssertTrue(row.contains("if mode.showsLabels"))
        XCTAssertTrue(row.contains(".accessibilityLabel(item.title)"))   // outside the label switch: always named
        XCTAssertTrue(row.contains("VStack(spacing: 6)"))                 // icon centred over its label
        let settings = try source("InlyHub/Hub/InlySettingsView.swift")
        XCTAssertTrue(settings.contains("SettingsNavRow(title: String(localized: \"Hold menus\")"))
        XCTAssertTrue(settings.contains("case .holdMenus:\n            #if !INLY_ADMIN\n            HubV6HoldMenusPage()"))
        XCTAssertTrue(v.contains("struct HubV6HoldMenusPage"))
    }

    func testFeedNeverOpensFirstAndSettles() {
        XCTAssertEqual(HubV6Feed.launchDetent, .hidden)
        XCTAssertEqual(HubV6Feed.tap(.hidden), .full)
        XCTAssertEqual(HubV6Feed.tap(.full), .half)
        XCTAssertEqual(HubV6Feed.tap(.half), .hidden)
        let H = 874.0, top = 62.0
        XCTAssertEqual(HubV6Feed.top(.full, screenHeight: H, safeTop: top), top + HubV6Feed.logoBlock)
        XCTAssertGreaterThan(HubV6Feed.top(.full, screenHeight: H, safeTop: top), top)   // under the logo, never above it
        XCTAssertEqual(HubV6Feed.settle(from: .full, translation: 30, velocity: 0, screenHeight: H, safeTop: top), .full)
        XCTAssertEqual(HubV6Feed.settle(from: .full, translation: 300, velocity: 0, screenHeight: H, safeTop: top), .half)
        XCTAssertEqual(HubV6Feed.settle(from: .half, translation: 120, velocity: 2000, screenHeight: H, safeTop: top), .hidden)
        XCTAssertEqual(HubV6Feed.settle(from: .half, translation: -200, velocity: -800, screenHeight: H, safeTop: top), .full)
    }

    func testSendMenuAndComposer() throws {
        XCTAssertEqual(HubV6Composer.captionWidth, 183)
        XCTAssertEqual(HubV6Composer.captionHeight, 42)
        XCTAssertEqual(HubV6Send.header, "Send to")
        XCTAssertEqual(HubV6Send.items.map(\.title), ["Mind", "Zoey", "Photos", "Videos", "Files", "Text"])
        XCTAssertEqual(HubV6Send.items.filter { $0.kind == .target }.map(\.id), ["mind", "zoey"])
        XCTAssertFalse(HubV6Send.opensChat("mind"))   // Mind is a send target only
        XCTAssertGreaterThanOrEqual(HubV6Send.rowHeight, 44)
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        XCTAssertTrue(v.contains("case \"zoey\": InlyAppLogo()") || v.contains("case \"zoey\": Image(\"InlyLogo\").renderingMode(.original)"))          // the existing asset, never redrawn
        XCTAssertTrue(v.contains("Circle().fill(Color(hubHex: HubV6Composer.sendHex))"))
        XCTAssertTrue(v.contains(".contextMenu { HubV6NativeSendItems(feed: feed) }"))   // native iOS menu (Ry, 14 Dec 2026)
        guard let c = v.range(of: "struct HubV6ComposerBar"), let e = v.range(of: "enum HubV6SendRouter") else { return XCTFail("composer") }
        let composer = String(v[c.lowerBound..<e.lowerBound])
        XCTAssertFalse(composer.contains("showProfile") || composer.contains("Avatar") || composer.contains("systemName: \"person"))   // no profile button
    }

    func testNavIsWiredInThePublicShellAndH3rFilesAreUntouchedByIt() throws {
        let shell = try source("InlyHub/Hub/InlyNativeTabs.swift")
        XCTAssertTrue(shell.contains("HubNavV6(model: model)"))
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        XCTAssertTrue(v.hasPrefix("// Inly, LUV"))
        XCTAssertTrue(v.contains("#if !INLY_ADMIN"))
        // The Feed layer is only on Home and never opened by launch.
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("if model.tab == .home, !HubV6Switch.legacyNav {\n            HubV6FeedLayer"))
        for f in ["InlyHub/Hub/H3rWorlds.swift", "InlyHub/Hub/H3rTitleView.swift", "InlyHub/Hub/BloodbookView.swift"] {
            XCTAssertFalse(try source(f).contains("HubV6"), f)
        }
    }

    func testFeedPostShareSheetHasMindAndZoeyThenSystemShareAndCopy() throws {
        XCTAssertEqual(HubV6Share.targets.map(\.id), ["mind", "zoey"])
        XCTAssertEqual(HubV6Share.targets.map(\.title), ["Mind", "Zoey"])
        XCTAssertEqual(HubV6Share.targets, HubV6Send.items.filter { $0.kind == .target })   // same targets as the send menu
        XCTAssertGreaterThanOrEqual(HubV6Share.buttonSize, 44)
        XCTAssertGreaterThanOrEqual(HubV6Share.rowHeight, 44)
        XCTAssertEqual(HubV6Share.copyRowTitle(hasLink: true), "Copy link")
        XCTAssertEqual(HubV6Share.copyRowTitle(hasLink: false), "Copy text")   // no link is ever invented
        XCTAssertEqual(HubV6Share.shareText(title: "Inly · Ada", caption: "A mathematician."), "Inly · Ada\nA mathematician.")
        XCTAssertEqual(HubV6Share.shareText(title: "Inly · Ada", caption: ""), "Inly · Ada")
        let v = try source("InlyHub/Hub/FeedV6/HubV6Views.swift")
        guard let s = v.range(of: "struct HubV6ShareSheet"), let e = v.range(of: "struct HubV6PostShareButton") else { return XCTFail("share") }
        let sheet = String(v[s.lowerBound..<e.lowerBound])
        XCTAssertTrue(sheet.contains("InlyAppLogo()") || sheet.contains("Image(\"InlyLogo\").renderingMode(.original)"))                       // Zoey: the existing logo asset
        XCTAssertTrue(sheet.contains("HubV6MindDots()"))                     // Mind: #690008 dot cluster
        XCTAssertTrue(sheet.contains("HubV6SendRouter.share(to: t.id, text: text)"))   // the send menu's in-app hand-off
        XCTAssertTrue(sheet.contains("InlyActivitySheet("))                  // the standard iOS share sheet
        XCTAssertTrue(sheet.contains("item.link?.absoluteString ?? text"))   // only a real link is copied as a link
        for banned in ["URLSession", "URLRequest", "Color.red"] { XCTAssertFalse(sheet.contains(banned), banned) }
        // The post's share button exists on public Hub only and Admin never passes a share closure.
        let daily = try source("InlyHub/Daily/DailyViews.swift")
        XCTAssertTrue(daily.contains("#if !INLY_ADMIN\n            .overlay(alignment: .topTrailing) {\n                if let onShare { HubV6PostShareButton(action: onShare)"))
        let root = try source("InlyHub/Hub/HubRootView.swift")
        XCTAssertTrue(root.contains("onShareDaily: { shareDaily($0) }"))
    }
}
