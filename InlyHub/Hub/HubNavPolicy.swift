// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv: the public nav's rules in one place, so the Linux harness (Tools/LuvLookbookLinux) can check
// them without SwiftUI. Ry's spec: a clean X-style floating bar that hides on scroll down and comes back on scroll up;
// holding H3r opens the world switch (H3r, Bloodbook, REDROOM, logos only, #690008 splash); holding LUV opens its
// rooms. Home has no hold (its profile is the in-screen button). Admin keeps its own rules and never reads this.

import Foundation

enum HubNavPolicy {
    /// Public: the tabs whose hold opens a menu. Fixes the 12:59 nav branch, which had dropped the H3r world switch.
    static func publicHoldOpensMenu(_ tab: HubTab) -> Bool {
        tab == .luv || tab == .her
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
}
