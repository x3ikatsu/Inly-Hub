import Foundation

/// Visual contract for the public Inly SI chat. Foundation only, so the style tests can run on the Mac.
/// The only red is #690008. Inly SI bubbles are #1C1C1E. Nothing here draws the logo.
enum CompanionChatStyle {
    /// #1C1C1E
    static let bubbleRed = 28.0 / 255.0
    static let bubbleGreen = 28.0 / 255.0
    static let bubbleBlue = 30.0 / 255.0
    static let bubbleCorner: CGFloat = 18
    /// Inly SI bubbles stay left, with room on the right. No tail.
    static let inlyRightMargin: CGFloat = 36
    static let bubbleMaxWidth: CGFloat = 300

    /// #690008. Same channels as InlyCrimson.brand. Opaque fill behind the white mic glyph.
    static let micRed = 105.0 / 255.0
    static let micGreen = 0.0
    static let micBlue = 8.0 / 255.0
    /// White glyph on the mic, for contrast.
    static let glyphRed = 1.0
    static let glyphGreen = 1.0
    static let glyphBlue = 1.0

    /// Muted grey for placeholders, status lines and timestamps. About 7:1 on black.
    static let mutedGrey = 0.62

    static let placeholder = String(localized: "Message Inly SI")
    static let sideMargin: CGFloat = 16
    /// Gap between the pill and the home indicator (the safe area already clears the indicator).
    static let bottomGap: CGFloat = 10

    /// Camera, Photos, Files. Scan stays out of this menu; the document scanner has no row here.
    static let popoverItems = [String(localized: "Camera"), String(localized: "Photos"), String(localized: "Files")]
    static let hiddenItems = [String(localized: "Scan")]

    static let reactionKey = InlySettingsKey.chatReaction.rawValue
    static let timestampGap: TimeInterval = 5 * 60

    static func showsTimestamp(previous: Date?, current: Date) -> Bool {
        guard let previous else { return true }
        return current.timeIntervalSince(previous) >= timestampGap
    }

    /// Latest Inly SI reply only, and only when a capture hook set a mark. No reaction store otherwise.
    static func reactionMark(isInly: Bool, isNotice: Bool, isLatestInly: Bool, override: String?) -> String? {
        guard isInly, !isNotice, isLatestInly else { return nil }
        let trimmed = override?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Reduce Motion cross-fades. Otherwise the menu scales up from the + and fades in.
    static func menuTransitionName(reduceMotion: Bool) -> String {
        reduceMotion ? "opacity" : "scaleAndOpacity"
    }

    static func channel(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func luminance(r: Double, g: Double, b: Double) -> Double {
        0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    static func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let l1 = luminance(r: a.0, g: a.1, b: a.2)
        let l2 = luminance(r: b.0, g: b.1, b: b.2)
        let hi = max(l1, l2), lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    static var micContrast: Double {
        contrast((glyphRed, glyphGreen, glyphBlue), (micRed, micGreen, micBlue))
    }

    /// Locked description of the public chrome. The style test compares this string.
    static var snapshot: String {
        let contrast = String(format: "%.2f", micContrast)
        return [
            "background #000000",
            "header material ultraThin dark",
            "bubble #1C1C1E corner \(Int(bubbleCorner)) tail none align leading rightMargin \(Int(inlyRightMargin))",
            "reaction bottomLeading insideBubble",
            "status center muted noBubble",
            "timestamp center muted noBubble gap \(Int(timestampGap))",
            "bar material ultraThin dark pill side \(Int(sideMargin)) bottom \(Int(bottomGap))",
            "plus leading round",
            "placeholder \(placeholder)",
            "mic #690008 circle whiteGlyph contrast \(contrast)",
            "popover \(popoverItems.joined(separator: ",")) material ultraThin \(menuTransitionName(reduceMotion: false)) reduceMotion \(menuTransitionName(reduceMotion: true))",
            "hidden \(hiddenItems.joined(separator: ","))"
        ].joined(separator: "\n")
    }
}
