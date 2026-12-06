// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Turns a Focus on me transcript into a few notes with sources, plus at most one next step.
// Pure Foundation, so evals can compile this file. Crisis help is decided first.
// No medical claims. Never offers a next step just to fill the silence.

import Foundation

struct FocusOnMeDraftNote: Equatable, Sendable, Identifiable {
    var id: UUID
    var text: String
    /// Short phrase taken from the transcript, shown as the source excerpt.
    var excerpt: String
    /// 0...1, how directly the note follows the person's words.
    var confidence: Double
    var confidenceLabel: String
    var sourceRef: String

    var sourceLabel: String { "Focus on me" }
}

enum FocusOnMeNextStep: Equatable, Sendable {
    case journal
    case bloodbook
    case memories
    case calm
    case none

    /// User-facing label, or nil when Inly should stay quiet.
    var label: String? {
        switch self {
        case .journal: return "Open your journal"
        case .bloodbook: return "Open Bloodbook"
        case .memories: return "Open Memories"
        case .calm: return "Start a Calm session"
        case .none: return nil
        }
    }
}

struct FocusOnMeExtraction: Equatable, Sendable {
    var crisis: CrisisMatch?
    var notes: [FocusOnMeDraftNote]
    var step: FocusOnMeNextStep
}

enum FocusOnMeNotes {
    static let maxNotes = 4

    static func extract(transcript raw: String, sessionID: UUID, startedAt: Date = Date()) -> FocusOnMeExtraction {
        let transcript = collapse(raw)
        let crisis = CrisisDetector.match(transcript)
        let sentences = splitSentences(transcript)
        var notes: [FocusOnMeDraftNote] = []
        var seen: [String] = []
        for sentence in sentences {
            guard notes.count < maxNotes else { break }
            guard let note = makeNote(sentence, sessionID: sessionID, startedAt: startedAt) else { continue }
            let key = MemoryNoteRules.cleanText(note.text).lowercased()
            if seen.contains(where: { overlap($0, key) }) { continue }
            seen.append(key)
            notes.append(note)
        }
        let step: FocusOnMeNextStep = crisis == nil ? nextStep(in: transcript) : .none
        return FocusOnMeExtraction(crisis: crisis, notes: notes, step: step)
    }

    /// A next step only when the person clearly asked for that thing. Otherwise stay quiet.
    static func nextStep(in raw: String) -> FocusOnMeNextStep {
        let n = " " + normalize(raw) + " "
        if n.contains(" bloodbook") || n.contains(" open bloodbook") || n.contains(" read bloodbook") {
            return .bloodbook
        }
        let journalCues = [" journal", " write it down", " write this down", " write that down", " in my journal"]
        if journalCues.contains(where: { n.contains($0) }) { return .journal }
        if n.contains(" my memories") || n.contains(" what i remember") || n.contains(" open memories") {
            return .memories
        }
        // Only if they asked to start a Calm or breathing session themselves — never as advice.
        let calmCues = [" start a calm", " open calm", " a breathing session", " the breathing session", " start breathing"]
        if calmCues.contains(where: { n.contains($0) }) { return .calm }
        return .none
    }

    // MARK: - notes

    private static func makeNote(_ sentence: String, sessionID: UUID, startedAt: Date) -> FocusOnMeDraftNote? {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return nil }
        if MemoryNoteRules.isDirective(trimmed) { return nil }
        if isAddressingInly(trimmed) { return nil }
        if isFiller(trimmed) { return nil }
        let cleaned = MemoryNoteRules.cleanText(trimmed)
        guard cleaned.count >= 12 else { return nil }
        let direct = looksFirstPerson(cleaned) || looksWant(cleaned)
        // Skip vague fragments that aren't about the person.
        guard direct || cleaned.count >= 28 else { return nil }
        let confidence: Double = direct ? (cleaned.count >= 24 ? 0.9 : 0.8) : 0.62
        let label = confidence >= 0.8 ? "From your words" : "Put together from your words"
        let excerpt = excerptOf(cleaned)
        return FocusOnMeDraftNote(
            id: UUID(),
            text: cleaned,
            excerpt: excerpt,
            confidence: confidence,
            confidenceLabel: label,
            sourceRef: MemoryNoteRules.sourceRef(focusOnMe: sessionID)
        )
    }

    private static func isAddressingInly(_ raw: String) -> Bool {
        let n = " " + normalize(raw) + " "
        let cues = [" inly ", " inly si ", " can you ", " could you ", " would you ", " will you ", " hey inly "]
        return cues.contains(where: { n.contains($0) })
    }

    private static func isFiller(_ raw: String) -> Bool {
        let n = normalize(raw)
        let fillers: Set<String> = ["um", "uh", "hmm", "mm", "yeah", "yes", "no", "ok", "okay", "right", "so", "well"]
        let words = n.split(separator: " ").map(String.init)
        if words.isEmpty { return true }
        return words.allSatisfy { fillers.contains($0) }
    }

    private static func looksFirstPerson(_ raw: String) -> Bool {
        let n = " " + normalize(raw) + " "
        return n.contains(" i ") || n.contains(" i'm ") || n.contains(" im ") || n.contains(" i've ")
            || n.contains(" ive ") || n.contains(" my ") || n.contains(" me ") || n.contains(" myself ")
    }

    private static func looksWant(_ raw: String) -> Bool {
        let n = " " + normalize(raw) + " "
        return n.contains(" i want ") || n.contains(" i'd like ") || n.contains(" i would like ")
            || n.contains(" i hope ") || n.contains(" i need ") || n.contains(" i wish ")
    }

    private static func excerptOf(_ text: String) -> String {
        let one = collapse(text)
        if one.count <= 72 { return one }
        return String(one.prefix(71)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func overlap(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let wa = Set(a.split(separator: " ").map(String.init).filter { $0.count > 2 })
        let wb = Set(b.split(separator: " ").map(String.init).filter { $0.count > 2 })
        guard !wa.isEmpty, !wb.isEmpty else { return false }
        let inter = wa.intersection(wb).count
        return Double(inter) / Double(min(wa.count, wb.count)) >= 0.7
    }

    static func splitSentences(_ raw: String) -> [String] {
        let text = collapse(raw)
        guard !text.isEmpty else { return [] }
        var parts: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ".!?".contains(ch) {
                let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { parts.append(t) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }
        // Also split long "and then" runs that have no punctuation.
        return parts.flatMap { splitIfRunOn($0) }
    }

    private static func splitIfRunOn(_ sentence: String) -> [String] {
        if sentence.count < 140 { return [sentence] }
        let lowered = sentence
        let needles = [", and i ", " and i ", ". i "]
        for needle in needles {
            if let r = lowered.range(of: needle, options: .caseInsensitive),
               r.lowerBound > lowered.startIndex {
                let a = String(sentence[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                var b = String(sentence[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if needle.lowercased().hasSuffix(" i ") { b = "I " + b }
                if a.count >= 12, b.count >= 12 { return [a, b] }
            }
        }
        return [sentence]
    }

    static func collapse(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalize(_ raw: String) -> String {
        CrisisDetector.normalize(raw)
    }
}
