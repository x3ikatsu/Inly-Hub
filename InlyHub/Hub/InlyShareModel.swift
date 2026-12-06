// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The one social-share model for Inly Hub. Pure Foundation (no UIKit), so it is tested on Linux and iOS alike.
// Every share in Hub goes through this: Person of the Day, Word of the Day, an H3r title, a diagnostics report.
//
// Rules (Ry, 1 Dec 2026: "this should work how all social media services share things"):
//  - Two image sizes: 1080x1350 (4:5, a feed post) and 1080x1920 (9:16, a Story).
//  - Copy Link exists only when a REAL link exists. No link is ever invented: with no web page configured there is no
//    link, so the sheet shows Share and Save Image only.
//  - A link carries ONLY the card's public ID. No user ID, no session, no tracking, no query.
//  - Memory, Bloodbook and diagnostics are private. They never get a link, whatever is configured.

import Foundation

/// The two sizes every card is made in. Pixels, not points.
enum InlyShareFormat: String, CaseIterable, Identifiable, Sendable {
    case feed    // 4:5, Instagram / X / Threads feed
    case story   // 9:16, Stories

    var id: String { rawValue }

    var pixelWidth: Int { 1080 }
    var pixelHeight: Int { self == .feed ? 1350 : 1920 }

    /// The card is laid out in points at 3x, so 360 x 450 is exactly 1080 x 1350 and 360 x 640 is exactly 1080 x 1920.
    static let renderScale: Double = 3
    var pointWidth: Double { Double(pixelWidth) / Self.renderScale }
    var pointHeight: Double { Double(pixelHeight) / Self.renderScale }

    /// Stories lose the top and bottom of the frame under the app's own bars. Keep the words clear of them.
    var safeVertical: Double { self == .story ? 56 : 0 }

    var label: String { self == .feed ? "Post" : "Story" }
}

/// What kind of thing is being shared. Decides whether a link is allowed at all.
enum InlyShareKind: String, Sendable {
    case wordOfTheDay
    case personOfTheDay
    case h3rTitle
    case memory        // private, never a link
    case bloodbook     // private, never a link
    case diagnostics   // private, never a link
    case yourSessions  // private (a person's own usage), never a link

    /// Only public cards can have a link.
    var allowsLink: Bool {
        switch self {
        case .wordOfTheDay, .personOfTheDay, .h3rTitle: return true
        case .memory, .bloodbook, .diagnostics, .yourSessions: return false
        }
    }

    /// Only these have a picture card. A diagnostics report is plain text.
    var hasImageCard: Bool { self != .diagnostics }
}

enum InlyShareConfig {
    /// The public web address that serves a card page, with Open Graph tags so a link previews in X and iMessage.
    /// nil until Inly has one, and then NO link is made, nothing is invented. Set it only to a real, live address.
    static let publicBaseURL: URL? = nil
}

enum InlyShareLink {
    /// The link for one card, or nil when there is no real link to give.
    /// `base` is injectable for tests; the app passes `InlyShareConfig.publicBaseURL`.
    static func url(kind: InlyShareKind, publicID: String, base: URL? = InlyShareConfig.publicBaseURL) -> URL? {
        guard kind.allowsLink, let base, let id = cleanPublicID(publicID) else { return nil }
        // base/c/<id>, nothing else: no query, no fragment, no user or session.
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        let trimmed = comps?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        comps?.path = "/" + (trimmed.isEmpty ? "" : trimmed + "/") + "c/" + id
        comps?.query = nil
        comps?.fragment = nil
        comps?.user = nil
        comps?.password = nil
        return comps?.url
    }

    /// A public ID is a short slug of a card in the public catalog: letters, digits, dash. Nothing else survives.
    static func cleanPublicID(_ raw: String) -> String? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        var out = ""
        for ch in raw.lowercased() {
            if allowed.contains(ch) { out.append(ch) }
            else if ch == " " || ch == "_" || ch == "." { out.append("-") }
        }
        while out.contains("--") { out = out.replacingOccurrences(of: "--", with: "-") }
        out = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if out.count > 64 { out = String(out.prefix(64)).trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
        return out.isEmpty ? nil : out
    }
}

/// Everything a share needs, in one value. Built by the call site, shown by the one share component.
struct InlyShareItem: Identifiable, Sendable {
    let id = UUID()
    var kind: InlyShareKind
    var publicID: String
    /// The short title in the share-sheet header and as the image's name, e.g. "Inly · Ada Lovelace".
    var title: String
    /// A line or two of text that goes with the picture. Plain words, no tracking.
    var caption: String
    /// Plain text for kinds with no picture (diagnostics).
    var plainText: String? = nil
    /// An existing public link a call site already owns (an H3r title's page). Still only used when the kind allows it.
    var existingURL: URL? = nil

    /// The real link, or nil. This is the ONLY place a link is decided.
    var link: URL? {
        guard kind.allowsLink else { return nil }
        return existingURL ?? InlyShareLink.url(kind: kind, publicID: publicID)
    }

    var canCopyLink: Bool { link != nil }

    /// The file name a saved or shared picture gets.
    func fileName(_ format: InlyShareFormat) -> String {
        "Inly-\(InlyShareLink.cleanPublicID(publicID) ?? "card")-\(format.rawValue).png"
    }
}
