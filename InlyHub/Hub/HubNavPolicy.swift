// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv: the public nav's rules in one place, so the Linux harness (Tools/LuvLookbookLinux) can check
// them without SwiftUI. Ry's spec: a clean X-style floating bar that hides on scroll down and comes back on scroll up;
// holding H3r opens the world switch (H3r, Bloodbook, REDROOM, logos only, #690008 splash); holding LUV opens its
// rooms. Admin keeps its own rules and never reads this.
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
}
