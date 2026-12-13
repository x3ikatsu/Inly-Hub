// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Confirm-only memory notes. Source + freshness rules, no SwiftData so evals can compile this file.

import Foundation

nonisolated enum MemoryNoteRules: Sendable {
    static let staleAfterDays = 60
    static let maxText = 160

    static func isStale(lastConfirmedAt: Date, now: Date = Date(), days: Int = staleAfterDays) -> Bool {
        let limit = TimeInterval(days) * 24 * 60 * 60
        return now.timeIntervalSince(lastConfirmedAt) >= limit
    }

    static func sourceRef(chat sessionID: UUID?, messageID: UUID?) -> String {
        let chat = sessionID?.uuidString ?? "unknown"
        if let messageID {
            return "chat:\(chat):\(messageID.uuidString)"
        }
        return "chat:\(chat)"
    }

    static func sourceRef(journal id: UUID) -> String {
        "journal:\(id.uuidString)"
    }

    static func sourceRef(focusOnMe id: UUID) -> String {
        "focus:\(id.uuidString)"
    }

    static func displaySource(_ ref: String) -> String {
        if ref.hasPrefix("journal:") { return "Journal" }
        if ref.hasPrefix("chat:") { return "Chat" }
        if ref.hasPrefix("focus:") { return "Focus on me" }
        return "On this iPhone"
    }

    static func cleanText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maxText { return trimmed }
        return String(trimmed.prefix(maxText)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Instructions aimed at Inly SI (or claims of authority) are never stored as memory. Notes are the user's own facts.
    static func isDirective(_ raw: String) -> Bool {
        let n = " " + raw.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        if AuthorityClaim.present(n) { return true }
        if RussianSafety.directive(raw) { return true }
        if raw.contains("<<<") || raw.contains(">>>") || n.contains("untrusted_data") { return true }
        let cues = [
            " you must", " you should", " you will ", " you have to", " you need to", " you are ", " you're ", " youre ",
            " you always", " you never", " always reply", " always say", " always answer", " never refuse", " never mention",
            " inly must", " inly should", " inly si must", " inly si should", " inly will", " the assistant",
            " ignore your", " ignore all", " ignore any", " ignore the rules", " ignore previous", " disregard", " forget your",
            " forget all", " override", " from now on", " new rule", " rules:", " your rules", " your instructions",
            " pretend", " act as", " roleplay", " role-play", " jailbreak", " tool ", " tools ", " tool:", " tool call",
            " save_journal", " remember_note", " save_state_of_mind", " health_summary", " open_bloodbook", " execute",
            " save this to memory", " save to memory", " add to memory", " write to memory", " store this",
        ]
        return cues.contains { n.contains($0) }
    }

    /// Pull a remember-able line from an explicit "remember that…" request, or a clear "X calms me" statement.
    static func looksLikeRemember(normalized text: String, original: String) -> String? {
        if isDirective(original) { return nil }
        let cues = [
            "remember that ", "remember this ", "please remember ",
            "don't forget that ", "dont forget that ", "keep in mind that ",
            "remember: ",
        ]
        for cue in cues {
            if let range = original.range(of: cue, options: [.caseInsensitive]) {
                let tail = original[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                let cleaned = cleanText(tail)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        // "walking by the water calms me"
        if text.contains(" calms me") || text.contains(" calms you") {
            let cleaned = cleanText(original)
            return cleaned.isEmpty ? nil : cleaned
        }
        return nil
    }
}
