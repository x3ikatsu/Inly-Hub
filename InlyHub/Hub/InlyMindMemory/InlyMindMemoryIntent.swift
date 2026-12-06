// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Zoey's memory phrases: the classifier hook and the conversation around it. Planned, not live (see
// InlyMindMemoryStore.swift). The classifier only labels the user's text; Hub decides everything else (what text to
// keep, which item "that" means, when to ask). Today the labels come from Inly-written rules. Research's on-phone
// memory classifier (Inly-made, no outside model) drops in by conforming to `InlyMindMemoryClassifier`; see
// docs/MODEL-HOOK.md. No network, no logging of the user's words.

import Foundation

/// Exactly the six labels of Research's on-phone memory classifier. Raw values are the model's label strings.
nonisolated enum InlyMindMemoryLabel: String, CaseIterable, Codable, Sendable {
    case remember
    case list
    case forgetLast = "forget_last"
    case forgetSpecific = "forget_specific"
    case forgetAll = "forget_all"
    case other
}

/// One label plus how sure the classifier is (0...1).
nonisolated struct InlyMindMemoryClassification: Equatable, Sendable {
    let label: InlyMindMemoryLabel
    let confidence: Double

    init(_ label: InlyMindMemoryLabel, confidence: Double) {
        self.label = label
        self.confidence = min(1, max(0, confidence.isFinite ? confidence : 0))
    }
}

/// The model hook. Input: the user's own message text, exactly as typed or dictated (never attachments, file names
/// or media descriptions). Output: one of the six labels and a confidence. Synchronous, on this iPhone, no network.
nonisolated protocol InlyMindMemoryClassifier: Sendable {
    func classify(_ text: String) -> InlyMindMemoryClassification
}

/// The default classifier until Research's model passes on the iPhone. Imperative phrases only, so "I forget things"
/// or "do you forget stuff?" stay `other`. "Don't forget that …" is a remember cue, not a forget.
nonisolated struct InlyMindMemoryRulesClassifier: InlyMindMemoryClassifier {
    init() {}

    static let politePrefixes = [
        "hey zoey", "zoey", "hey", "ok", "okay", "actually", "never mind", "nevermind", "please", "can you",
        "could you", "would you", "will you", "i want you to", "i need you to", "i'd like you to", "just", "and",
    ]
    static let rememberCues = [
        "remember that ", "remember this", "please remember ", "don't forget that ", "keep in mind that ", "remember: ",
        "remember i ", "remember my ",
    ]
    static let listPhrases = [
        "what do you remember", "what do you know about me", "what have you remembered", "what are you remembering",
        "what do you have on me", "what do you keep about me", "what have you kept", "what's in your memory",
        "what is in your memory", "show me what you remember", "list what you remember", "tell me what you remember",
        "show me your memories", "list your memories", "what do you remember about me",
    ]
    /// Verbs that always mean Zoey's memory.
    static let forgetVerbs = ["forget", "stop remembering", "don't remember", "unremember"]
    /// Verbs that mean her memory only when the rest says so ("delete that memory", "wipe your memory"), so
    /// "delete that" about a journal entry or a photo is left to the normal chat.
    static let weakForgetVerbs = ["delete", "erase", "remove", "wipe", "clear"]
    static let memoryWords = ["memory", "memories", "what you know", "what you remember", "what you kept", "about me"]
    static let allTargets = [
        "everything", "all of it", "it all", "all about me", "all my memories", "all memories", "all of my memories",
        "all that you know", "all you know", "your memory", "your memories", "every memory", "all of them",
        "what you know about me", "everything you know", "everything about me", "everything you remember", "about me",
    ]
    static let lastTargets = [
        "that", "it", "this", "that one", "this one", "about it", "about that", "what i just said",
        "what i said", "the last thing", "the last one", "the last thing i said", "the last thing i told you",
        "that last one", "that memory", "that please", "it please",
    ]

    static func normalize(_ raw: String) -> String {
        var t = raw.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        t = t.replacingOccurrences(of: "dont ", with: "don't ").replacingOccurrences(of: "whats ", with: "what's ")
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " .!?,;:"))
    }

    /// Drops leading politeness ("hey zoey, can you please …") so the command word comes first.
    static func stripPolite(_ text: String) -> String {
        var t = text
        var changed = true
        while changed {
            changed = false
            for p in politePrefixes where t == p || t.hasPrefix(p + " ") || t.hasPrefix(p + ",") {
                t = String(t.dropFirst(p.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
                changed = true
            }
        }
        return t
    }

    /// The verb and what follows it, when the message is a forget command. Nil otherwise.
    static func forgetTarget(_ normalized: String) -> String? {
        let t = stripPolite(normalized)
        func rest(after verb: String) -> String {
            String(t.dropFirst(verb.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
                .replacingOccurrences(of: " please", with: "").trimmingCharacters(in: .whitespaces)
        }
        for verb in forgetVerbs.sorted(by: { $0.count > $1.count }) where t == verb || t.hasPrefix(verb + " ") {
            return rest(after: verb)
        }
        for verb in weakForgetVerbs where t.hasPrefix(verb + " ") {
            let r = rest(after: verb)
            guard memoryWords.contains(where: { r.contains($0) }) else { return nil }
            // "delete that memory" → "that"; "wipe your memory" stays an all-target.
            for tail in [" memory", " memories"] where r.hasSuffix(tail) && !r.hasPrefix("your") && !r.hasPrefix("all") && !r.hasPrefix("every") {
                return String(r.dropLast(tail.count)).trimmingCharacters(in: .whitespaces)
            }
            return r
        }
        return nil
    }

    func classify(_ text: String) -> InlyMindMemoryClassification {
        let n = Self.normalize(text)
        guard !n.isEmpty else { return .init(.other, confidence: 1) }
        // Remember first: "don't forget that I hate mornings" contains "forget that".
        let polite = Self.stripPolite(n)
        if Self.rememberCues.contains(where: { polite.hasPrefix($0) || n.hasPrefix($0) }) {
            return .init(.remember, confidence: 0.9)
        }
        if Self.listPhrases.contains(where: { polite.hasPrefix($0) || n.contains($0) }) {
            return .init(.list, confidence: 0.95)
        }
        guard let full = Self.forgetTarget(n) else { return .init(.other, confidence: 0.9) }
        // "forget it, let's talk about rain": only the clause right after the verb is the target.
        let target = full.split(separator: ",", maxSplits: 1).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        if Self.allTargets.contains(where: { target == $0 || target.hasPrefix($0 + " ") || target.hasPrefix("about " + $0) }) {
            return .init(.forgetAll, confidence: 0.95)
        }
        if target.isEmpty || Self.lastTargets.contains(target) {
            return .init(.forgetLast, confidence: 0.9)
        }
        return .init(.forgetSpecific, confidence: 0.85)
    }
}

/// Hub-side text work the classifier never does: the line to keep, and what a forget_specific points at.
nonisolated enum InlyMindMemoryPhrases {
    /// The thing to keep from a remember message ("remember that I sleep badly" → "I sleep badly").
    static func rememberText(_ raw: String) -> String {
        let cues = ["remember that ", "remember this: ", "remember this ", "please remember ", "don't forget that ",
                    "dont forget that ", "don\u{2019}t forget that ", "keep in mind that ", "remember: ", "remember "]
        for cue in cues {
            if let r = raw.range(of: cue, options: [.caseInsensitive]) {
                return InlyMindMemoryRules.clean(String(raw[r.upperBound...]))
            }
        }
        return InlyMindMemoryRules.clean(raw)
    }

    static let stopWords: Set<String> = [
        "the", "a", "an", "about", "that", "this", "my", "me", "i", "i'm", "im", "is", "am", "are", "was", "of", "to",
        "and", "or", "thing", "things", "stuff", "memory", "what", "said", "you", "your", "it", "in", "on", "for",
        "with", "have", "had", "please", "one", "bit", "part",
    ]

    static func words(_ text: String) -> Set<String> {
        let n = InlyMindMemoryRulesClassifier.normalize(text)
        return Set(n.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
            .filter { $0.count >= 3 && !stopWords.contains($0) })
    }

    /// Items a forget_specific message points at, best first. Computed from the store each time; never indexed.
    static func matches(_ raw: String, in items: [InlyMindMemoryItem]) -> [InlyMindMemoryItem] {
        let target = InlyMindMemoryRulesClassifier.forgetTarget(InlyMindMemoryRulesClassifier.normalize(raw))
            ?? InlyMindMemoryRulesClassifier.normalize(raw)
        let cleanedTarget = target.replacingOccurrences(of: "the thing about ", with: "")
            .replacingOccurrences(of: "about ", with: "").replacingOccurrences(of: "that ", with: "")
            .trimmingCharacters(in: .whitespaces)
        if !cleanedTarget.isEmpty {
            let exact = items.filter { InlyMindMemoryRulesClassifier.normalize($0.text).contains(cleanedTarget) }
            if !exact.isEmpty { return exact }
        }
        let want = words(target)
        guard !want.isEmpty else { return [] }
        let scored = items.map { ($0, words($0.text).intersection(want).count) }.filter { $0.1 > 0 }
        guard let best = scored.map(\.1).max() else { return [] }
        return scored.filter { $0.1 == best }.map(\.0)
    }

    static let yes: Set<String> = ["yes", "yeah", "yep", "yes please", "do it", "confirm", "sure", "ok", "okay", "yes forget it",
                                   "yes delete it", "yes forget everything", "go ahead"]
    static let no: Set<String> = ["no", "nope", "cancel", "never mind", "nevermind", "keep it", "don't", "stop", "no thanks", "wait"]
}

/// What one turn did. `line` never contains memory text, so a chat transcript (SwiftData) never holds a copy: the
/// list and the choices are drawn live from the sealed store by InlyMindMemoryCard.
enum InlyMindMemoryOutcome: Equatable {
    case notMemory
    case remembered(InlyMindMemoryItem)
    case alreadyKept(InlyMindMemoryItem)
    case listed([InlyMindMemoryItem])
    case forgot([InlyMindMemoryItem])
    case forgotEverything(count: Int)
    case chooseToForget([InlyMindMemoryItem])
    case confirmForgetAll(count: Int)
    case nothingToForget
    case cancelled
    case locked
    case full
    case failed

    static let listLine = "Here's everything I keep about you on this iPhone."
    static let chooseLine = "Which one should I forget?"
    static let forgetAllSuffix = "It's deleted from this iPhone. Say yes to confirm."

    /// True for the forget_all question, so the chat can put the confirm buttons under it.
    static func isForgetAllQuestion(_ line: String) -> Bool {
        line.hasPrefix("Forget all ") && line.hasSuffix(forgetAllSuffix)
    }

    var line: String? {
        switch self {
        case .notMemory: return nil
        case .remembered: return "Got it. I'll keep that on this iPhone."
        case .alreadyKept: return "I already have that."
        case .listed(let items): return items.isEmpty ? "I don't have anything stored about you." : Self.listLine
        case .forgot: return "Forgotten. It's deleted from this iPhone."
        case .forgotEverything: return "Done. Everything I kept about you is deleted from this iPhone."
        case .chooseToForget: return Self.chooseLine
        case .confirmForgetAll(let n):
            return "Forget all \(n == 1 ? "1 thing" : "\(n) things") I keep about you? \(Self.forgetAllSuffix)"
        case .nothingToForget: return "There's nothing like that stored."
        case .cancelled: return "Okay. I kept everything."
        case .locked: return "I can't open my memory while your iPhone is locked. Nothing changed."
        case .full: return "My memory is full. Ask me what I remember and forget something first."
        case .failed: return "That didn't go through. Nothing changed. Try again."
        }
    }
}

/// The conversation around the store: classify, resolve "that", ask when it is ambiguous, and always ask before
/// forgetting everything. Holds only ids (never text) and is purged inside every forget.
final class InlyMindMemoryChat: InlyMindMemoryDerivedCopy {
    /// Below this, a model's label is treated as `other` and the message goes to the normal chat.
    static let minimumConfidence = 0.6

    let store: InlyMindMemoryStore
    var classifier: InlyMindMemoryClassifier

    enum Pending: Equatable {
        case none
        case choose([UUID])
        case forgetAll
    }

    private(set) var pending: Pending = .none
    /// The item "that" means: the last one remembered, or the only one in the last list.
    private(set) var lastReferenced: UUID?
    /// Ids shown by the last list, when it had more than one item ("that" is then ambiguous).
    private(set) var lastListed: [UUID] = []

    init(store: InlyMindMemoryStore, classifier: InlyMindMemoryClassifier = InlyMindMemoryRulesClassifier()) {
        self.store = store
        self.classifier = classifier
        store.register(self)
    }

    var surfaceName: String { "conversation referent" }

    func purge(_ items: [InlyMindMemoryItem]) {
        let ids = Set(items.map(\.id))
        if let r = lastReferenced, ids.contains(r) { lastReferenced = nil }
        lastListed.removeAll { ids.contains($0) }
        if case .choose(let c) = pending {
            let left = c.filter { !ids.contains($0) }
            pending = left.isEmpty ? .none : .choose(left)
        }
    }

    func purgeAll() {
        lastReferenced = nil
        lastListed = []
        pending = .none
    }

    func retains(_ item: InlyMindMemoryItem) -> Bool {
        if lastReferenced == item.id || lastListed.contains(item.id) { return true }
        if case .choose(let c) = pending, c.contains(item.id) { return true }
        return false
    }

    /// The choices waiting for a pick, read live from the store (for InlyMindMemoryCard).
    func pendingChoices() -> [InlyMindMemoryItem] {
        guard case .choose(let ids) = pending, case .items(let all) = store.list() else { return [] }
        return all.filter { ids.contains($0.id) }
    }

    func classify(_ text: String) -> InlyMindMemoryLabel {
        let c = classifier.classify(text)
        return c.confidence >= Self.minimumConfidence ? c.label : .other
    }

    /// True when this message is about Zoey's memory (or answers her pending question). The chat tags such lines
    /// `omitsBackup` BEFORE handling them, so they are never backed up, summarized or learned from.
    func isMemoryTurn(_ text: String) -> Bool {
        pending != .none || classify(text) != .other
    }

    /// One user message. `.notMemory` means the normal chat handles it.
    func handle(_ text: String) -> InlyMindMemoryOutcome {
        let n = InlyMindMemoryRulesClassifier.normalize(text)
        switch pending {
        case .forgetAll:
            pending = .none
            if InlyMindMemoryPhrases.yes.contains(n) { return confirmForgetAll() }
            if InlyMindMemoryPhrases.no.contains(n) { return .cancelled }
            // Anything else drops the question; nothing is wiped without a clear yes.
        case .choose(let ids):
            if InlyMindMemoryPhrases.no.contains(n) { pending = .none; return .cancelled }
            if let pick = pickFromChoice(n, ids: ids) { return choose(pick) }
            pending = .none
        case .none:
            break
        }

        switch classify(text) {
        case .other:
            return .notMemory
        case .remember:
            switch store.remember(InlyMindMemoryPhrases.rememberText(text)) {
            case .saved(let item): lastReferenced = item.id; lastListed = []; return .remembered(item)
            case .alreadyKept(let item): lastReferenced = item.id; lastListed = []; return .alreadyKept(item)
            case .empty: return .notMemory
            case .full: return .full
            case .unavailable: return .locked
            case .failed: return .failed
            }
        case .list:
            guard case .items(let items) = store.list() else { return .locked }
            if items.count == 1 { lastReferenced = items[0].id; lastListed = [] } else { lastReferenced = nil; lastListed = items.map(\.id) }
            return .listed(items)
        case .forgetLast:
            guard case .items(let items) = store.list() else { return .locked }
            if let id = lastReferenced, items.contains(where: { $0.id == id }) { return forget([id]) }
            let shown = items.filter { lastListed.contains($0.id) }
            let options = shown.isEmpty ? items : shown
            if options.isEmpty { return .nothingToForget }
            pending = .choose(options.map(\.id))
            return .chooseToForget(options)
        case .forgetSpecific:
            guard case .items(let items) = store.list() else { return .locked }
            let hits = InlyMindMemoryPhrases.matches(text, in: items)
            if hits.count == 1 { return forget([hits[0].id]) }
            if hits.isEmpty { return .nothingToForget }
            pending = .choose(hits.map(\.id))
            return .chooseToForget(hits)
        case .forgetAll:
            guard case .items(let items) = store.list() else { return .locked }
            if items.isEmpty { return .nothingToForget }
            pending = .forgetAll
            return .confirmForgetAll(count: items.count)
        }
    }

    /// The card's Forget button, or a typed pick. Hard delete.
    func choose(_ id: UUID) -> InlyMindMemoryOutcome {
        pending = .none
        return forget([id])
    }

    /// The single clear confirm for forget_all, then a hard delete of everything.
    func confirmForgetAll() -> InlyMindMemoryOutcome {
        pending = .none
        switch store.forgetAll() {
        case .forgot(let items): return items.isEmpty ? .nothingToForget : .forgotEverything(count: items.count)
        case .unavailable: return .locked
        case .notFound: return .nothingToForget
        case .failed: return .failed
        }
    }

    func cancel() -> InlyMindMemoryOutcome {
        pending = .none
        return .cancelled
    }

    private func forget(_ ids: Set<UUID>) -> InlyMindMemoryOutcome {
        switch store.forget(ids: ids) {
        case .forgot(let items): return .forgot(items)
        case .notFound: return .nothingToForget
        case .unavailable: return .locked
        case .failed: return .failed
        }
    }

    /// "1", "the first one", "the second", or words that match exactly one of the choices.
    private func pickFromChoice(_ n: String, ids: [UUID]) -> UUID? {
        let ordinals = ["1": 0, "first": 0, "the first": 0, "the first one": 0, "2": 1, "second": 1, "the second": 1,
                        "the second one": 1, "3": 2, "third": 2, "the third": 2, "the third one": 2]
        if let i = ordinals[n], i < ids.count { return ids[i] }
        guard case .items(let all) = store.list() else { return nil }
        let options = all.filter { ids.contains($0.id) }
        let hits = InlyMindMemoryPhrases.matches(n, in: options)
        return hits.count == 1 ? hits[0].id : nil
    }
}
