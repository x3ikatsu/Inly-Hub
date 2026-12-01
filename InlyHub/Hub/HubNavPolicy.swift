// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv: the public nav's rules in one place, so the Linux harness (Tools/LuvLookbookLinux) can check
// them without SwiftUI. Ry's spec: a clean X-style floating bar that hides on scroll down and comes back on scroll up;
// holding H3r opens the world switch (H3r, Bloodbook, REDROOM, logos only, #690008 splash); holding LUV opens the
// icon-only capsule of the three worlds you are not in (LUV, Collections, Lookbook, Drops). Admin keeps its own rules and never reads this.
// whole-hub (Ry, 29 Nov 2026: "profile stays when you click profile in the home holding menu in the nav", "everything
// you do is in the nav", "basic game mechanics"): Home now has a hold menu too (Profile, Memory, About, Settings; the
// Home profile dot is gone). Every hold menu works like a game quick-select: press and hold, slide over the rows (a
// crisp tick on each new row), release to pick. Slide off and release to cancel. Release without sliding leaves the
// menu open for a tap. No confirmation steps.

import Foundation

enum HubNavPolicy {
    /// Public: the tabs whose hold opens a menu. Fixes the 12:59 nav branch, which had dropped the H3r world switch.
    static func publicHoldOpensMenu(_ tab: HubTab) -> Bool {
        tab == .home || tab == .luv || tab == .her
    }

    /// What lifting the finger does after a hold opened a menu (press, slide, release).
    enum HoldRelease: Equatable {
        /// Pick the row (or world half) under the finger.
        case pick(Int)
        /// The finger slid off the card: close, nothing picked.
        case cancel
        /// The finger never left the tab: leave the menu open for a tap (or a second press-slide).
        case stayOpen
    }

    static func holdRelease(hovered: Int?, slid: Bool) -> HoldRelease {
        if let hovered { return .pick(hovered) }
        return slid ? .cancel : .stayOpen
    }

    /// The finger's slot in a card of `count` equal slots laid along one axis (rows: y, H3r halves: x), measured from
    /// the card's leading edge. nil outside the card (`cross` is the other axis, inside 0..<crossLength).
    static func holdSlot(along: Double, length: Double, cross: Double, crossLength: Double, count: Int) -> Int? {
        guard count > 0, length > 0, along >= 0, along < length, cross >= 0, cross < crossLength else { return nil }
        return min(count - 1, Int(along / (length / Double(count))))
    }

    /// Hold time before the menu opens. Was 0.30 s (LUV and H3r look-specs); Ry, 29 Nov 2026, asked for 2x quicker nav, so 0.15 s. The menu itself appears on that frame.
    nonisolated static let publicHoldDelay: Double = 0.15

    enum Retap: Equatable {
        /// Close any sheet or menu and scroll the page to the top. The page itself stays.
        case scrollToTop
        /// In a LUV room: cross-fade back to LUV's own page (which always shows a concept piece, never blank).
        case backToLuvPage
    }

    static func publicRetap(tab: HubTab, luvRoomOpen: Bool) -> Retap {
        tab == .luv && luvRoomOpen ? .backToLuvPage : .scrollToTop
    }

    /// Public: a tap on the page never closes a LUV room. Only the Home menu has a tap-to-dismiss layer. (At
    /// 2129cd87 an invisible full-screen layer sat over LUV rooms, so the first tap on the bar or the page was
    /// swallowed and dropped the room: the blank page and the "menu needs two taps" in Ry's video.)
    static func publicDismissLayerShown(menu: Bool, luvRoomOpen: Bool) -> Bool {
        menu
    }

    /// Public: the bar hides on scroll down and returns on scroll up on every page, LUV rooms included.
    static func publicScrollMovesBar(menu: Bool, luvRoomOpen: Bool) -> Bool {
        !menu
    }

    // MARK: Home point field (whole-hub home)

    /// The field never draws faster than this.
    static let pointFieldMaxFPS: Double = 30

    /// The field animates only on screen, in the foreground, outside Low Power Mode and without Reduce Motion;
    /// otherwise it holds a static constellation.
    static func pointFieldAnimates(onScreen: Bool, active: Bool, lowPower: Bool, reduceMotion: Bool) -> Bool {
        onScreen && active && !lowPower && !reduceMotion
    }

    // MARK: Profile hold bubble (public)

    /// Width of the Inly (Home) Liquid Glass hold card, which includes the profile header.
    static let holdCardWidth: Double = 280
    /// Width of the H3r logos-only world card (its own style, no profile header).
    static let holdRoomsCardWidth: Double = 220
    /// LUV hold capsule (look-spec §3 / Ry 1 Dec 2026 video): 72 pt wide, 52 pt icon rows, no text.
    static let holdLuvCapsuleWidth: Double = 72
    static let holdLuvRowHeight: Double = 52
    static let holdLuvMarkSize: Double = 28
    static let holdLuvCorner: Double = 15
    static let holdProfileHeaderHeight: Double = 72
    static let holdRowHeight: Double = 52
    static let holdWorldHeight: Double = 104

    /// The profile row and Your Sessions appear only when holding the Inly mark in the nav (Ry, 1 Dec 2026).
    /// LUV and H3r holds keep their own items and never show either.
    static func publicHoldShowsProfile(_ tab: HubTab?) -> Bool {
        tab == .home
    }

    static func publicHoldCardWidth(_ tab: HubTab?) -> Double {
        if tab == .luv { return holdLuvCapsuleWidth }
        return publicHoldShowsProfile(tab) ? holdCardWidth : holdRoomsCardWidth
    }

    /// Home rows under the profile header, in order. Your Sessions is first. About is gone (it lives in Settings).
    /// No Add account and no Sign Out: one username per phone.
    static let publicHomeHoldRows: [String] = ["sessions", "memories", "settings"]

    /// These labels must never appear in a public hold menu.
    static let publicHoldForbiddenTitles: [String] = [
        "About", "Add account", "Sign Out", "Sign out", "Sign out of all devices"
    ]

    static func publicHoldMenuAllows(_ title: String) -> Bool {
        !publicHoldForbiddenTitles.contains { title.caseInsensitiveCompare($0) == .orderedSame }
    }

    /// A hit in the hold card: the profile header, a row under it, or an H3r world half below the rows.
    enum HoldHit: Equatable, Sendable {
        case profile
        case row(Int)
        case world(Int)
    }

    /// Geometry for the finger in a card that starts with a profile header, then `rowCount` equal rows,
    /// then optional H3r world halves of `worldHeight`.
    static func holdHit(
        x: Double,
        y: Double,
        width: Double,
        headerHeight: Double,
        rowHeight: Double,
        rowCount: Int,
        worldHeight: Double,
        worldCount: Int
    ) -> HoldHit? {
        guard width > 0, x >= 0, x < width, y >= 0 else { return nil }
        if headerHeight > 0, y < headerHeight { return .profile }
        let rowsTop = headerHeight
        let rowsHeight = Double(max(rowCount, 0)) * rowHeight
        if rowCount > 0, rowHeight > 0, y >= rowsTop, y < rowsTop + rowsHeight {
            return .row(min(rowCount - 1, Int((y - rowsTop) / rowHeight)))
        }
        let worldsTop = rowsTop + rowsHeight
        if worldCount > 0, worldHeight > 0, y >= worldsTop, y < worldsTop + worldHeight {
            return .world(min(worldCount - 1, Int(x / (width / Double(worldCount)))))
        }
        return nil
    }
}
