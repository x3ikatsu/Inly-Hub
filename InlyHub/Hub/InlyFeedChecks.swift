// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// CONCEPT, test copy only (Ry, 15–16 Dec 2026). Nothing here is shown until Ry sees screenshots.
// "Mind Verified" goes under a breaking-news post only when the post is big enough on X (6,000 views),
// has context, and Mind has actually checked it. Views alone never earn the label.
// Before a model or dataset is used, unclear rights stay do-not-use.
// The app follows the user's laws from the phone region setting, not GPS.

import Foundation

enum InlyMindVerified {
    static let viewFloor = 6000

    /// True only after Mind has checked the post, it is breaking news, it has context, and views reached 6,000.
    static func shows(isBreakingNews: Bool, views: Int, hasContext: Bool, mindChecked: Bool) -> Bool {
        isBreakingNews && hasContext && mindChecked && views >= viewFloor
    }
}

enum InlyRightsCheck {
    enum Decision: Equatable {
        case allowed
        case doNotUse
    }

    /// Unclear rights stay do-not-use. A clear yes is required before use.
    static func decision(rightsClear: Bool, banned: Bool) -> Decision {
        if banned || !rightsClear { return .doNotUse }
        return .allowed
    }
}

enum InlyUserLaws {
    /// Phone region setting, never a GPS fix.
    static func regionIdentifier(locale: Locale = .current) -> String? {
        locale.region?.identifier
    }
}
