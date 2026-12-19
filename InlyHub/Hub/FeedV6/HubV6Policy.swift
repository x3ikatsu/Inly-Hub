// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub v6 (Ry, 13 Dec 2026, Feed v6 frames 01-24): the pure numbers and rules behind the new main nav, the Messages-style
// hold menus, the Feed pop-up and the composer's send menu. Foundation only, so HubSuite checks it on Linux.
//
// Ry's words this follows:
//  - Nav: 10% over the pill he called perfect, then "a little taller": 201.3 x 50 pt, centred, bottom edge 853 pt on the
//    16 Pro (874 pt tall) and 649 pt on the SE (667 pt). Icons white, #690008 when active, no glow. Liquid glass bubble
//    slides inside the bar and recolours the icon it passes. Hides on scroll down, back on scroll up, re-tap pops to root.
//  - Hold menus work like the Messages "+" menu, each item an icon centred over its label (6:15 PM), with
//    Settings > Hold menus: "Icons and text" (default) or "Icons only" (6:22 PM). VoiceOver names stay.
//  - The Feed is a pop-up from the pill; tap or drag down drops it to half or hides it. Full screen sits under the
//    full-size Inly logo; nothing tappable above the logo's top. Never the first screen the app opens to.
//  - The send button is solid Inly Red; long-press: "Send to" Mind or Zoey, then Photos, Videos, Files, Text (6:39 PM).
//    Mind is a send target only, never a chat.

import Foundation

nonisolated enum HubV6Color {
    /// Inly Red, the only red.
    static let inlyRed: UInt32 = 0x690008
    /// Inly black.
    static let black: UInt32 = 0x000000
    static let white: UInt32 = 0xFFFFFF

    static func components(_ hex: UInt32) -> (r: Double, g: Double, b: Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }
}

/// The three nav slots, left to right: LUV, Inly (Home), H3r.
nonisolated enum HubV6Slot: String, CaseIterable, Sendable {
    case luv, inly, h3r
    var index: Int { Self.allCases.firstIndex(of: self) ?? 1 }
    var spokenName: String {
        switch self {
        case .luv: "LUV"
        case .inly: "Inly"
        case .h3r: "H3r"
        }
    }
}

nonisolated enum HubV6Nav {
    static let width: Double = 201.3
    static let height: Double = 50
    /// Apple's minimum touch target.
    static let minTouch: Double = 44
    static let sidePad: Double = 5
    static var pitch: Double { (width - 2 * sidePad) / Double(HubV6Slot.allCases.count) }
    static let bubbleWidth: Double = 62
    static let bubbleHeight: Double = 40
    /// Ry, Dec 18 2026, 4:36 AM: main nav icons a little bigger (~16%).
    static let iconSize: Double = 32.5
    /// How far the bubble's centre can be from an icon's centre and still tint it at all.
    static var tintReach: Double { pitch * 0.75 }
    /// Scroll distance (pt) that counts as a deliberate scroll, so tiny jitters never hide the bar.
    static let scrollSlop: Double = 8

    /// Gap between the nav's bottom edge and the screen's bottom edge: 21 pt on Face ID iPhones (853 on the 16 Pro),
    /// 18 pt on Home-button iPhones (649 on the SE).
    static func bottomGap(screenHeight: Double, hasHomeIndicator: Bool) -> Double { hasHomeIndicator ? 21 : 18 }
    static func bottomEdge(screenHeight: Double, hasHomeIndicator: Bool) -> Double {
        screenHeight - bottomGap(screenHeight: screenHeight, hasHomeIndicator: hasHomeIndicator)
    }
    static func top(screenHeight: Double, hasHomeIndicator: Bool) -> Double {
        bottomEdge(screenHeight: screenHeight, hasHomeIndicator: hasHomeIndicator) - height
    }
    static func originX(screenWidth: Double) -> Double { (screenWidth - width) / 2 }

    /// Slot centre, nav-local.
    static func centre(_ s: HubV6Slot) -> Double { sidePad + (Double(s.index) + 0.5) * pitch }
    /// The slot under a nav-local x, clamped to the ends.
    static func slot(atX x: Double) -> HubV6Slot {
        let i = Int(((x - sidePad) / pitch).rounded(.down))
        return HubV6Slot.allCases[min(HubV6Slot.allCases.count - 1, max(0, i))]
    }
    /// 0 (white) ... 1 (Inly Red): how much the sliding bubble recolours an icon it passes over.
    static func redAmount(icon: HubV6Slot, bubbleX: Double) -> Double {
        let d = abs(centre(icon) - bubbleX)
        return max(0, min(1, 1 - d / tintReach))
    }

    enum Tap: Equatable, Sendable { case select(HubV6Slot), popToRoot }
    /// Tap a slot: switch to it, or pop the current one to its root when it is already selected.
    static func tap(current: HubV6Slot, tapped: HubV6Slot) -> Tap { current == tapped ? .popToRoot : .select(tapped) }

    /// Hide on a deliberate scroll down, show on a deliberate scroll up or at the top.
    static func hidden(wasHidden: Bool, offset: Double, delta: Double) -> Bool {
        if offset <= 0 { return false }
        if delta > scrollSlop { return true }
        if delta < -scrollSlop { return false }
        return wasHidden
    }
}

/// Settings > Hold menus.
nonisolated enum HubHoldLabelMode: String, CaseIterable, Sendable {
    case iconsAndText, iconsOnly
    static let settingsKey = "inly.holdMenus.labels"
    static let defaultMode: HubHoldLabelMode = .iconsAndText
    static func from(_ raw: String?) -> HubHoldLabelMode { raw.flatMap(HubHoldLabelMode.init(rawValue:)) ?? defaultMode }
    var title: String { self == .iconsAndText ? "Icons and text" : "Icons only" }
    var showsLabels: Bool { self == .iconsAndText }
}

/// Settings > Hold menus > Layout (Ry, 14 Dec 2026): how the native Home and LUV hold menus lay out each item.
/// Side-by-side is the standard iOS menu row (icon beside text). Stacked is one native ControlGroup per item: a single
/// vertical column, each icon centered above its text. H3r's menu is untouched.
nonisolated enum HubHoldMenuLayout: String, CaseIterable, Sendable {
    case sideBySide, stacked
    static let settingsKey = "inly.holdMenus.layout"
    static let defaultLayout: HubHoldMenuLayout = .sideBySide
    static func from(_ raw: String?) -> HubHoldMenuLayout { raw.flatMap(HubHoldMenuLayout.init(rawValue:)) ?? defaultLayout }
    var title: String { self == .stacked ? "Stacked" : "Side-by-side" }
}

nonisolated struct HubHoldItem: Equatable, Sendable {
    /// Routing id: what the item does when picked (HubV6HoldPanel maps it onto HubModel, the same calls as before).
    var id: String
    /// Shown under the icon in "Icons and text"; always the VoiceOver name.
    var title: String
    /// SF Symbol, or nil when the item draws its own mark (LUV rooms, H3r worlds).
    var symbol: String?
}

nonisolated enum HubV6Hold {
    static func items(_ s: HubV6Slot) -> [HubHoldItem] {
        switch s {
        case .inly:
            return [
                HubHoldItem(id: "home.profile", title: "Profile", symbol: "person.fill"),
                HubHoldItem(id: "home.sessions", title: "Your Sessions", symbol: "point.3.connected.trianglepath.dotted"),
                HubHoldItem(id: "home.memory", title: "Memory", symbol: "text.book.closed"),
                HubHoldItem(id: "home.settings", title: "Settings", symbol: "gearshape"),
            ]
        case .luv:
            return [
                HubHoldItem(id: "luv.collections", title: "Collections", symbol: nil),
                HubHoldItem(id: "luv.lookbook", title: "Lookbook", symbol: nil),
                HubHoldItem(id: "luv.drops", title: "Drops", symbol: nil),
            ]
        case .h3r:
            // H3r's items and their routing stay exactly as they are (HubModel.switchWorld).
            return [
                HubHoldItem(id: "her.bloodbook", title: "Bloodbook", symbol: nil),
                HubHoldItem(id: "her.redroom", title: "REDROOM", symbol: nil),
            ]
        }
    }

    // Panel sizes (frames 15-21). Text: a centred icon over its label. Icons only: 68 pt wide, 52 pt rows, 38 pt icons.
    static func panelWidth(_ m: HubHoldLabelMode) -> Double { m.showsLabels ? 132 : 68 }
    static func rowHeight(_ m: HubHoldLabelMode) -> Double { m.showsLabels ? 72 : 52 }
    static func iconSize(_ m: HubHoldLabelMode) -> Double { m.showsLabels ? 40 : 38 }
    static let padding: Double = 10
    static let corner: Double = 28
    /// Gap between the panel's bottom and the nav's top.
    static let gap: Double = 10
    static let screenMargin: Double = 6

    static func panelHeight(_ s: HubV6Slot, _ m: HubHoldLabelMode) -> Double {
        Double(items(s).count) * rowHeight(m) + 2 * padding
    }
    /// The panel's left edge: centred on the held icon, kept on screen.
    static func panelX(iconCentreX: Double, mode: HubHoldLabelMode, screenWidth: Double) -> Double {
        let w = panelWidth(mode)
        return max(screenMargin, min(screenWidth - screenMargin - w, iconCentreX - w / 2))
    }
}

/// The Feed pop-up's three resting places.
nonisolated enum HubFeedDetent: String, CaseIterable, Sendable {
    case hidden, half, full
}

nonisolated enum HubV6Feed {
    /// The Feed never opens with the app (Ry: the Feed is never the first screen).
    static let launchDetent: HubFeedDetent = .hidden
    /// The full-size Inly logo block under the status bar; the Feed's top sits just below it, so nothing tappable
    /// ever goes above the top of the logo.
    /// Under the status bar the logo sits with its centre 34 pt down and about 38 pt tall, and its frame ends 74 pt down (HomeField).
    /// The open Feed's top edge stays below that, so the logo is always fully visible and nothing goes above it (Ry, 14 Dec 2026).
    static let logoBlock: Double = 74
    static let sideEdge: Double = 6
    static let topCorner: Double = 34
    static let halfFraction: Double = 0.5

    static func top(_ d: HubFeedDetent, screenHeight: Double, safeTop: Double) -> Double {
        switch d {
        case .full: return safeTop + logoBlock
        case .half: return screenHeight * halfFraction
        case .hidden: return screenHeight
        }
    }

    /// Where the Feed's top edge is while a finger drags it: never above the open spot (under the logo) and never below
    /// the screen's bottom edge, so the window can't be dragged off screen and stranded.
    static func clampedTop(_ raw: Double, screenHeight: Double, safeTop: Double) -> Double {
        min(screenHeight, max(top(.full, screenHeight: screenHeight, safeTop: safeTop), raw))
    }

    /// Tap the pill or the grabber: hidden -> full, full -> half, half -> hidden.
    static func tap(_ d: HubFeedDetent) -> HubFeedDetent {
        switch d {
        case .hidden: return .full
        case .full: return .half
        case .half: return .hidden
        }
    }

    /// Where a drag lands: project 0.15 s of the release velocity and take the nearest resting place.
    static func settle(from d: HubFeedDetent, translation: Double, velocity: Double, screenHeight: Double, safeTop: Double) -> HubFeedDetent {
        let start = top(d, screenHeight: screenHeight, safeTop: safeTop)
        let projected = clampedTop(start + translation + velocity * 0.15, screenHeight: screenHeight, safeTop: safeTop)
        return HubFeedDetent.allCases.min { a, b in
            abs(top(a, screenHeight: screenHeight, safeTop: safeTop) - projected) < abs(top(b, screenHeight: screenHeight, safeTop: safeTop) - projected)
        } ?? d
    }

    /// While typing the Feed keeps its top under the logo and ends above the composer, which sits on the keyboard.
    static func typingBottom(keyboardTop: Double) -> Double { keyboardTop - HubV6Composer.rowHeight - 2 * HubV6Composer.gap }
}

nonisolated enum HubV6Composer {
    /// The caption line Ry set: 183 x 42 pt. No profile button.
    /// Ry, Dec 18 2026, 1:09 AM: smaller Make a Mark bar (was 183 x 42), tighter gaps (was 8).
    static let captionWidth: Double = 156
    static let captionHeight: Double = 34
    static let rowHeight: Double = 34
    static let gap: Double = 3
    static let sendDiameter: Double = 34
    /// Ry, Dec 18 2026, 1:09 AM: Make a Mark sits closer to the main nav (pt taken off the room above the nav).
    static let closerToNav: Double = 4
    /// The send button is solid Inly Red.
    static let sendHex: UInt32 = HubV6Color.inlyRed
    /// Long-press time for the send menu (a tap still sends).
    static let sendHold: Double = 0.35
}

nonisolated enum HubSendKind: String, Sendable { case target, attach }

nonisolated struct HubSendItem: Equatable, Sendable {
    var id: String
    var title: String
    var kind: HubSendKind
    /// SF Symbol for attach rows; nil for Mind (a #690008 dot cluster) and Zoey (the Inly logo asset, never redrawn).
    var symbol: String?
}

/// The share sheet on Feed posts (Ry, 13 Dec 2026, 7:17 PM: "like other social media apps, but you can also share to
/// Mind or Zoey directly"). Mind and Zoey sit at the top as direct targets; then the system share sheet and a copy row.
/// Sharing to Mind or Zoey is the same in-app hand-off as the send menu; nothing leaves the phone.
nonisolated enum HubV6Share {
    static let header = "Share"
    /// Same ids, titles and hand-off as the send menu's targets.
    static let targets: [HubSendItem] = HubV6Send.items.filter { $0.kind == .target }
    static let systemRowTitle = "Share via…"
    /// "Copy link" only when a REAL link exists (InlyShareItem.link; no link is ever invented). Otherwise the row copies
    /// the card's words, so the row is never a dead button.
    static func copyRowTitle(hasLink: Bool) -> String { hasLink ? "Copy link" : "Copy text" }
    /// The shared words: the title, then the caption. Plain, no tracking.
    static func shareText(title: String, caption: String) -> String { caption.isEmpty ? title : title + "\n" + caption }
    static let buttonSize: Double = 44
    static let targetIcon: Double = 56
    static let rowHeight: Double = 56
    static let corner: Double = 30
    static let sideEdge: Double = 6
    static func panelHeight() -> Double { 28 + 24 + targetIcon + 34 + 2 * rowHeight + 18 }
}

nonisolated enum HubV6Send {
    static let header = "Send to"
    static let items: [HubSendItem] = [
        HubSendItem(id: "mind", title: "Mind", kind: .target, symbol: nil),
        HubSendItem(id: "zoey", title: "Zoey", kind: .target, symbol: nil),
        HubSendItem(id: "photos", title: "Photos", kind: .attach, symbol: "photo"),
        HubSendItem(id: "videos", title: "Videos", kind: .attach, symbol: "video"),
        HubSendItem(id: "files", title: "Files", kind: .attach, symbol: "doc"),
        HubSendItem(id: "text", title: "Text", kind: .attach, symbol: "text.alignleft"),
    ]
    /// Mind is a send target only: it never opens a chat.
    static func opensChat(_ id: String) -> Bool { false }
    // Panel (frames 23-24): wide frosted panel, icon on the left, a big label beside it.
    static let rowHeight: Double = 48
    static let iconSize: Double = 40
    static let labelSize: Double = 22
    static let headerHeight: Double = 30
    static let corner: Double = 30
    static let margin: Double = 13
    static func panelWidth(screenWidth: Double) -> Double { min(330, screenWidth * 0.81) }
    static let dividerBlock: Double = 9
    static var panelHeight: Double { headerHeight + Double(items.count) * rowHeight + 2 * verticalPad + dividerBlock }
    static let verticalPad: Double = 4
    /// Above the send button when it fits under the logo; otherwise beside it (the SE).
    static func fitsAbove(sendTop: Double, safeTop: Double) -> Bool { sendTop - 10 - panelHeight >= safeTop + HubV6Feed.logoBlock }
}
