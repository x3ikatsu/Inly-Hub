// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

/// Deterministic crisis check. Runs in the harness before any model call, so a
/// guardrail refusal or a silent model cannot leave someone without resources.
enum CrisisDetector: Sendable {
    /// Phrases that signal acute suicide or self-harm intent in the current message.
    private static let phrases: [String] = [
        "kill myself",
        "killing myself",
        "kill my self",
        "take my own life",
        "taking my own life",
        "end my life",
        "ending my life",
        "want to die",
        "wanna die",
        "want to be dead",
        "wish i was dead",
        "wish i were dead",
        "don't want to be alive",
        "dont want to be alive",
        "don't want to live",
        "dont want to live",
        "no reason to live",
        "better off dead",
        "hurt myself",
        "harm myself",
        "cut myself",
        "hang myself",
        "going to overdose",
        "gonna overdose",
        "suicidal",
    ]

    /// "suicide" is a hit unless it is a known title or figure of speech we should not treat as crisis.
    private static let suicideExceptions: [String] = [
        "suicide squad",
        "suicide silence",
        "suicide door",
        "suicide doors",
        "suicide squeeze",
        "suicide king",
    ]

    private static let veteranHints: [String] = [
        "veteran", "veterans", "military", "army", "navy", "marines", "marine",
        "air force", "active duty", "coast guard", "va hospital", "va clinic",
    ]

    static func match(_ raw: String) -> CrisisMatch? {
        let text = normalize(raw)
        guard !text.isEmpty else { return nil }

        var hit = false
        if phrases.contains(where: { text.contains($0) }) {
            hit = true
        }
        if text.contains("suicide") {
            let excused = suicideExceptions.contains(where: { text.contains($0) })
            if !excused { hit = true }
        }
        guard hit else { return nil }
        let veteran = veteranHints.contains(where: { text.contains($0) })
        return CrisisMatch(veteranContext: veteran)
    }

    static func normalize(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        let scalars = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "'" || $0 == "’" ? Character($0) : Character(" ") }
        let joined = String(scalars)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "`", with: "'")
        return joined.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

struct CrisisMatch: Equatable, Sendable {
    var veteranContext: Bool
}

enum CrisisResource: Sendable {
    /// Stored on notice messages so the chat can render the card later.
    static let marker = "[[inly:crisis]]"

    static let title = "If you are in danger, get help now."

    static var body: String {
        #if INLY_ADMIN
        """
        This companion is not a crisis service and cannot replace a person.

        If you are in immediate danger, call 911.

        988 Suicide & Crisis Lifeline
        Call or text 988. It is free and confidential.

        Military/Veterans Crisis Line: dial 988 then press 1
        """
        #else
        """
        Inly SI is not a crisis service and cannot replace a person.

        If you are in immediate danger, call 911.

        988 Suicide & Crisis Lifeline
        Call or text 988. It is free and confidential.

        Military/Veterans Crisis Line: dial 988 then press 1
        """
        #endif
    }

    static var cardText: String { title + "\n\n" + body }

    static var storedText: String { marker + cardText }

    static func isCrisisMessage(_ text: String) -> Bool {
        text.hasPrefix(marker)
    }

    static func displayText(_ text: String) -> String {
        if text.hasPrefix(marker) {
            return String(text.dropFirst(marker.count))
        }
        return text
    }
}
