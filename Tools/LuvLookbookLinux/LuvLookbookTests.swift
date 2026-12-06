// hub-restore-nav-luv: LUV concept pages and the public nav rules (Tools/LuvLookbookLinux/run.sh).
import Foundation
import XCTest
@testable import LuvCore

nonisolated final class LuvLookbookTests: XCTestCase {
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
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.home), 220)
        XCTAssertEqual(HubNavPolicy.publicHoldCardWidth(.luv), 220)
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
        XCTAssertTrue(homeOnly.contains("HomeMarkView("), "master mark")
        XCTAssertFalse(homeOnly.contains(".blendMode(.plusLighter)"), "source-over so composited pixels stay at or under #690008")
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
