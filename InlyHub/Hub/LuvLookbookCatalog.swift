// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv (Ry, 29 Nov 2026: "what happened to everything we built for LUV ... day 0 problem"): what each
// LUV page shows. Marketing's v2 set (/workspace/inly/luv/hub-lookbook/app, 2048 px JPGs, bytes unchanged) is the
// first look in Lookbook, led by Ry's two locked finals, 07 campaign void and 09 stair train (v2.5). There is no 05.
// Every image is a CONCEPT: nothing is for sale, no price, no date, no "out now". Pure data so the Linux harness
// (Tools/LuvLookbookLinux) can check it without SwiftUI.

import Foundation

nonisolated enum LuvLook: String, CaseIterable, Sendable {
    case campaignVoid = "LuvLook07CampaignVoid"
    case campaignStairTrain = "LuvLook09CampaignStairTrain"
    case gownBackPanel = "LuvLook01GownBackPanel"
    case gownSleeve = "LuvLook02GownSleeve"
    case gownShoulderCape = "LuvLook03GownShoulderCape"
    case gownSeatedDiagonal = "LuvLook04GownSeatedDiagonal"
    case campaignPortrait = "LuvLook06CampaignPortrait"
    case campaignColonnade = "LuvLook08CampaignColonnade9x16"

    /// Asset catalog name (InlyHub/Assets.xcassets/LuvLookbook/<name>.imageset).
    var asset: String { rawValue }

    /// Marketing's file number (01...09, no 05).
    var number: Int { Int(rawValue.dropFirst("LuvLook".count).prefix(2)) ?? 0 }

    /// Ry locked these two (Inly All Hands, 29 Nov).
    var isLockedFinal: Bool { self == .campaignVoid || self == .campaignStairTrain }

    /// Pixel size of the shipped JPG (width, height). Long edge is 2048 for all eight.
    var pixelSize: (width: Int, height: Int) {
        switch self {
        case .gownBackPanel, .gownSleeve, .gownShoulderCape, .gownSeatedDiagonal: (1536, 2048)
        case .campaignPortrait: (2048, 1536)
        case .campaignVoid, .campaignStairTrain: (2048, 1152)
        case .campaignColonnade: (1152, 2048)
        }
    }

    /// width / height, so the page never crops the frame (the photograph carries the #690008; it is never cut off).
    var aspect: Double { Double(pixelSize.width) / Double(pixelSize.height) }

    /// VoiceOver only. Descriptive, never a product name or a price.
    var spokenDescription: String {
        switch self {
        case .campaignVoid: "LUV concept. Campaign, the void."
        case .campaignStairTrain: "LUV concept. Campaign, a gown's train on the stairs."
        case .gownBackPanel: "LUV concept. Gown, the back panel."
        case .gownSleeve: "LUV concept. Gown, the sleeve."
        case .gownShoulderCape: "LUV concept. Gown, the shoulder cape."
        case .gownSeatedDiagonal: "LUV concept. Gown, seated."
        case .campaignPortrait: "LUV concept. Campaign portrait."
        case .campaignColonnade: "LUV concept. Campaign, the colonnade."
        }
    }
}

nonisolated enum LuvLookbook {
    /// On every image, always. Nothing in LUV is out yet.
    static let label = "CONCEPT"

    /// Lookbook pages, swiped sideways: the two locked finals first, then the rest of the v2 set in Marketing's order.
    static let pages: [LuvLook] = [
        .campaignVoid, .campaignStairTrain,
        .gownBackPanel, .gownSleeve, .gownShoulderCape, .gownSeatedDiagonal, .campaignPortrait, .campaignColonnade,
    ]

    /// LUV's own page (no room picked): one piece at a time (tab-redo look-spec §5), the stair train final.
    static let hero: LuvLook = .campaignStairTrain

    /// Drops (tab-redo look-spec §7 pairs 07 void with Drops): one concept piece and a plain line that nothing is out.
    static let dropsConcept: LuvLook = .campaignVoid

    /// Honest copy only (no price, no date, no "buy"). Collections keeps 2129cd87's calm room and sentence.
    static let dropsLine = "No drop is out yet."
    static let lookbookLine = "The first look."

    /// Words that must never appear in LUV copy while nothing is for sale.
    static let forbiddenWords = ["buy", "price", "$", "shop", "available now", "out now", "add to bag", "order"]

    static var allCopy: [String] {
        [label, dropsLine, lookbookLine] + LuvLook.allCases.map(\.spokenDescription)
    }
}
