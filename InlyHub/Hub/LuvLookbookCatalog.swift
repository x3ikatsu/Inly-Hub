// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv (Ry, 29 Nov 2026: "what happened to everything we built for LUV ... day 0 problem"): what each
// LUV page shows. Marketing's v2 set (/workspace/inly/luv/hub-lookbook/app, 2048 px JPGs, bytes unchanged) is the
// first look in Lookbook, led by Ry's two locked finals, 07 campaign void and 09 stair train (v2.5). There is no 05.
// Every image is a CONCEPT: nothing is for sale, no price, no date, no "out now". Pure data so the Linux harness
// (Tools/LuvLookbookLinux) can check it without SwiftUI.

import Foundation

/// Editorial chapters for filtering the unified LUV house stream (matching Feed v6's pill grammar).
nonisolated enum LuvChapter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case campaign
    case gowns
    case saved

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .campaign: "Campaign"
        case .gowns: "Gowns"
        case .saved: "Saved"
        }
    }
}

nonisolated enum LuvLook: String, CaseIterable, Identifiable, Codable, Sendable {
    case campaignVoid = "LuvLook07CampaignVoid"
    case campaignStairTrain = "LuvLook09CampaignStairTrain"
    case gownBackPanel = "LuvLook01GownBackPanel"
    case gownSleeve = "LuvLook02GownSleeve"
    case gownShoulderCape = "LuvLook03GownShoulderCape"
    case gownSeatedDiagonal = "LuvLook04GownSeatedDiagonal"
    case campaignPortrait = "LuvLook06CampaignPortrait"
    case campaignColonnade = "LuvLook08CampaignColonnade9x16"

    var id: String { rawValue }

    /// Asset catalog name (InlyHub/Assets.xcassets/LuvLookbook/<name>.imageset).
    var asset: String { rawValue }

    /// Marketing's file number (01...09, no 05).
    var number: Int { Int(rawValue.dropFirst("LuvLook".count).prefix(2)) ?? 0 }

    /// Ry locked these two (Inly All Hands, 29 Nov).
    var isLockedFinal: Bool { self == .campaignVoid || self == .campaignStairTrain }

    /// Editorial chapter this plate belongs to.
    var chapter: LuvChapter {
        switch self {
        case .campaignVoid, .campaignStairTrain, .campaignPortrait, .campaignColonnade:
            .campaign
        case .gownBackPanel, .gownSleeve, .gownShoulderCape, .gownSeatedDiagonal:
            .gowns
        }
    }

    /// Short plate code shown in the editorial card header and runway strip.
    var plateCode: String {
        String(format: "PLATE %02d", number)
    }

    /// Two-digit index for the compact runway rail.
    var shortNumber: String {
        String(format: "%02d", number)
    }

    /// Editorial plate title (honest concept naming; never a product name or price).
    var editorialTitle: String {
        switch self {
        case .campaignVoid: "Campaign · The Void"
        case .campaignStairTrain: "Campaign · Stair Train"
        case .gownBackPanel: "Gown · Back Panel"
        case .gownSleeve: "Gown · The Sleeve"
        case .gownShoulderCape: "Gown · Shoulder Cape"
        case .gownSeatedDiagonal: "Gown · Seated Study"
        case .campaignPortrait: "Campaign · Portrait"
        case .campaignColonnade: "Campaign · Colonnade"
        }
    }

    /// Subtle classification tag for the card header and inspector sheet.
    var silhouetteTag: String {
        if isLockedFinal { return "Locked Final" }
        return chapter == .campaign ? "Campaign Study" : "Gown Study"
    }

    /// Brief, honest atelier concept study note (strictly free of forbidden commerce words).
    var editorialNote: String {
        switch self {
        case .campaignVoid:
            "Locked final concept frame. Deep negative space holding pure Inly Red in full frame."
        case .campaignStairTrain:
            "Locked final concept frame. Extended crimson train cascading across stone steps."
        case .gownBackPanel:
            "Atelier silhouette study focusing on the sculpted rear panel and vertical drape."
        case .gownSleeve:
            "Atelier sleeve study examining volume, fold weight, and shadow falloff."
        case .gownShoulderCape:
            "Atelier shoulder cape study balancing architectural structure with fluid hem."
        case .gownSeatedDiagonal:
            "Seated diagonal composition studying how the fabric gathers at rest."
        case .campaignPortrait:
            "Close campaign portrait framing tone, posture, and minimal contrast."
        case .campaignColonnade:
            "Vertical colonnade study pairing architectural columns with the LUV silhouette."
        }
    }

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

    /// Human-readable frame geometry for the look inspector.
    var aspectLabel: String {
        switch self {
        case .gownBackPanel, .gownSleeve, .gownShoulderCape, .gownSeatedDiagonal: "3:4 · 2048 px"
        case .campaignPortrait: "4:3 · 2048 px"
        case .campaignVoid, .campaignStairTrain: "16:9 · 2048 px"
        case .campaignColonnade: "9:16 · 2048 px"
        }
    }

    /// Plain text summary for native sharing (never invents a link or commerce copy).
    var shareSummary: String {
        "LUV · \(plateCode) — \(editorialTitle) (\(LuvLookbook.label))"
    }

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

    /// Lookbook pages, led by the two locked finals, then the rest of the v2 set in Marketing's order.
    static let pages: [LuvLook] = [
        .campaignVoid, .campaignStairTrain,
        .gownBackPanel, .gownSleeve, .gownShoulderCape, .gownSeatedDiagonal, .campaignPortrait, .campaignColonnade,
    ]

    /// LUV's own page (no room picked): the stair train final leads the house.
    static let hero: LuvLook = .campaignStairTrain

    /// Drops (tab-redo look-spec §7 pairs 07 void with Drops): one concept piece and a plain line that nothing is out.
    static let dropsConcept: LuvLook = .campaignVoid

    /// Honest copy only (no price, no date, no "buy").
    static let dropsLine = "No drop is out yet."
    static let lookbookLine = "The first look."
    static let collectionsLine = "LUV's collections land here first. The first one isn't out yet."

    /// Words that must never appear in LUV copy while nothing is for sale.
    static let forbiddenWords = ["buy", "price", "$", "shop", "available now", "out now", "add to bag", "order"]

    static var allCopy: [String] {
        [label, dropsLine, lookbookLine, collectionsLine]
            + LuvChapter.allCases.map(\.title)
            + LuvLook.allCases.flatMap { [$0.spokenDescription, $0.editorialTitle, $0.editorialNote, $0.silhouetteTag] }
    }
}

/// Pure, testable flow policy for the unified LUV house (mirroring Feed v6's scaling & reveal math).
nonisolated enum LuvHouseFlowPolicy {
    enum InspectorDetent: String, CaseIterable, Sendable {
        case half
        case full

        /// Fraction of screen height occupied by the sheet at this detent.
        var heightFraction: Double {
            switch self {
            case .half: 0.56
            case .full: 0.92
            }
        }
    }

    /// Filter the canonical 8-plate catalog by chapter while preserving Marketing's order.
    static func filteredLooks(chapter: LuvChapter, saved: Set<LuvLook>) -> [LuvLook] {
        switch chapter {
        case .all:
            LuvLookbook.pages
        case .campaign:
            LuvLookbook.pages.filter { $0.chapter == .campaign }
        case .gowns:
            LuvLookbook.pages.filter { $0.chapter == .gowns }
        case .saved:
            LuvLookbook.pages.filter { saved.contains($0) }
        }
    }

    /// Responsive action-row reveal (0...1) from the inspector sheet's current height scale (0...1).
    /// Mirrors Feed v6: secondary controls smoothly fade and collapse when dragged compact, and stay full at half/full.
    static func actionReveal(sheetScale: Double) -> Double {
        min(1, max(0, (sheetScale - 0.25) / 0.30))
    }

    /// Responsive action-row reveal (0...1) for the docked pinned look card, matching HubV6DockScale.actionReveal.
    static func dockActionReveal(cardHeight: Double) -> Double {
        min(1, max(0, (cardHeight - 106.0) / 16.0))
    }

    /// Nearest inspector detent from a projected height fraction.
    static func nearestDetent(heightFraction: Double) -> InspectorDetent {
        let midpoint = (InspectorDetent.half.heightFraction + InspectorDetent.full.heightFraction) / 2.0
        return heightFraction >= midpoint ? .full : .half
    }
}
