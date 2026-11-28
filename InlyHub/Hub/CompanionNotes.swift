// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import FoundationModels
import NaturalLanguage
import SwiftData

/// What a note is about.
nonisolated enum NoteKind: String, Codable, Sendable, CaseIterable {
    case preference, topic, whatHelped

    var label: String {
        switch self {
        case .preference: return "Preference"
        case .topic: return "Comes up often"
        case .whatHelped: return "What helped"
        }
    }
}

/// One short, functional note Inly keeps so it can help better over time.
/// Only these fields are stored, on this iPhone, in the same private store as the chat.
@Model
final class CompanionNote {
    @Attribute(.unique) var id: UUID
    /// At most 80 characters. No quotes, names, places or diagnoses (filtered before saving).
    var text: String
    var kindRaw: String
    var createdAt: Date
    /// Last time a chat brought this up again.
    var lastSeenAt: Date
    /// How many chats have brought it up.
    var count: Int
    /// Left out of the encrypted iCloud backup when the note was learned from a Health reading.
    var omitsBackup: Bool = false
    /// When Inly forgot this note. Nil while it still guides replies.
    var forgottenAt: Date? = nil

    init(id: UUID = UUID(), text: String, kind: NoteKind, createdAt: Date = .now, forgottenAt: Date? = nil) {
        self.id = id
        self.text = text
        self.kindRaw = kind.rawValue
        self.createdAt = createdAt
        self.lastSeenAt = createdAt
        self.count = 1
        self.forgottenAt = forgottenAt
    }

    var kind: NoteKind { NoteKind(rawValue: kindRaw) ?? .topic }
}

// MARK: Guided generation

@Generable
nonisolated enum DistilledKind {
    case preference
    case topic
    case whatHelped
}

@Generable
nonisolated struct DistilledNote {
    @Guide(description: "preference = how he wants Inly to answer or work with him; topic = a subject that keeps coming up; whatHelped = an approach or action he clearly said worked for him (only if he said so)")
    var kind: DistilledKind
    @Guide(description: "A short general note in plain words, under 70 characters, lowercase start, no quotes, no names of people or places, no health conditions. Example: prefers short, direct answers")
    var text: String
    @Guide(description: "The exact text of the existing note this one updates, or an empty string if it is new")
    var updates: String
}

@Generable
nonisolated struct DistilledNotes {
    @Guide(description: "Zero to three notes worth keeping from this conversation. Empty if nothing new and useful.", .maximumCount(3))
    var notes: [DistilledNote]
}

/// Distills, filters, dedupes and caps the notes. Nothing here touches the network.
enum NoteKeeper {
    static let maxNotes = 30
    static let maxLength = 80
    /// Notes put into the instructions (the most-seen, most-recent first).
    static let maxInjected = 12
    private static let pausedKey = "inlyLearningPaused"

    /// Off = no new notes are made. Existing notes still guide replies until cleared.
    static var isPaused: Bool {
        get { UserDefaults.standard.bool(forKey: pausedKey) }
        set { UserDefaults.standard.set(newValue, forKey: pausedKey) }
    }

    static func all(in context: ModelContext) -> [CompanionNote] {
        fetched(in: context).filter { $0.forgottenAt == nil }
    }

    static func forgotten(in context: ModelContext, now: Date = .now) -> [CompanionNote] {
        fetched(in: context).filter { InlyForgotten.isRecoverable(forgottenAt: $0.forgottenAt, now: now) }
    }

    static func markedForgotten(in context: ModelContext) -> [CompanionNote] {
        fetched(in: context).filter { $0.forgottenAt != nil }
    }

    static func exportAll(in context: ModelContext) -> [InlyBackupMemory] {
        fetched(in: context).filter { !$0.omitsBackup }.map { InlyBackupMemory(id: $0.id.uuidString, text: $0.text, forgottenAt: $0.forgottenAt, kind: $0.kindRaw) }
    }

    static func restore(_ note: CompanionNote, in context: ModelContext) {
        note.forgottenAt = nil
        note.lastSeenAt = .now
        try? context.save()
    }

    private static func fetched(in context: ModelContext) -> [CompanionNote] {
        (try? context.fetch(FetchDescriptor<CompanionNote>(sortBy: [SortDescriptor(\.lastSeenAt, order: .reverse)]))) ?? []
    }

    /// The short list that goes into the instructions.
    static func known(in context: ModelContext) -> [String] {
        all(in: context)
            .sorted { ($0.count, $0.lastSeenAt) > ($1.count, $1.lastSeenAt) }
            .prefix(maxInjected)
            .map { "\($0.kind == .whatHelped ? "what helped: " : $0.kind == .preference ? "prefers: " : "often brings up: ")\($0.text)" }
    }

    static func delete(_ note: CompanionNote, in context: ModelContext) {
        #if INLY_ADMIN
        context.delete(note)
        #else
        note.forgottenAt = .now
        #endif
        try? context.save()
    }

    static func clearAll(in context: ModelContext) {
        #if INLY_ADMIN
        try? context.delete(model: CompanionNote.self)
        #else
        for note in fetched(in: context) where note.forgottenAt == nil {
            note.forgottenAt = .now
        }
        #endif
        try? context.save()
    }

    private static let instructions = """
    You keep a few short, general notes so a private companion app can help one person better next time. \
    Keep only functional things: how he likes answers (length, style), subjects that keep coming up, and approaches that worked for him. \
    Never copy his words or quote him. Never include names of people, places, employers, addresses, dates, money amounts, \
    health conditions, diagnoses, medications, sexuality, religion or anything sensitive. Write general notes, not events. \
    If an existing note already covers it, update that note instead of adding a new one. If nothing is worth keeping, return no notes.
    """

    /// Turns part of a conversation into at most three notes. Returns what was saved (for the debug log).
    @discardableResult
    static func learn(from turns: [CompanionTurn], in context: ModelContext) async -> [String] {
        guard !isPaused, turns.contains(where: { $0.role == .me }) else { return [] }
        #if DEBUG
        // `-inlyForceAI rules` means no Foundation Models at all, including this background note pass.
        if UserDefaults.standard.string(forKey: "inlyForceAI") == "rules" { return [] }
        #endif
        // Distilling the person's own words is a content transformation, so it uses the permissive
        // guardrails meant for that. With the default ones, ordinary chats ("when should I leave?")
        // tripped "Safety guardrails were triggered" in the rigorous run, and the notes were lost.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        guard case .available = model.availability else { return [] }
        let existing = all(in: context)
        let lines = turns.suffix(12).map { ($0.role == .me ? "He: " : "Inly: ") + String($0.text.prefix(300)) }
        var prompt = ""
        if !existing.isEmpty {
            prompt += "Existing notes:\n" + existing.prefix(maxNotes).map { "- [\($0.kindRaw)] \($0.text)" }.joined(separator: "\n") + "\n\n"
        }
        prompt += "Conversation:\n" + lines.joined(separator: "\n") + "\n\nReturn up to three notes worth keeping."
        let distilled: [DistilledNote]
        do {
            let session = LanguageModelSession(model: model, instructions: instructions)
            let response = try await session.respond(to: prompt, generating: DistilledNotes.self,
                                                     options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 220))
            distilled = Array(response.content.notes.prefix(3)).filter { !InlyBackupCrypto.quotesHealth($0.text) }
        } catch {
            NoteLog.write("distill failed: \(error)")
            return []
        }
        guard !isPaused else { return [] }
        var saved: [String] = []
        for d in distilled {
            guard let text = clean(d.text) else {
                NoteLog.write("dropped by filter: \(d.text)")
                continue
            }
            let kind: NoteKind = switch d.kind {
            case .preference: .preference
            case .topic: .topic
            case .whatHelped: .whatHelped
            }
            let current = all(in: context)
            let target = d.updates.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let match = current.first(where: { !target.isEmpty && $0.text.lowercased() == target })
                ?? current.first(where: { similar($0.text, text) }) {
                match.lastSeenAt = .now
                match.count += 1
                if match.kind == kind, text.count <= maxLength { match.text = text }
                saved.append("updated [\(match.kindRaw)] \(match.text) ×\(match.count)")
            } else {
                context.insert(CompanionNote(text: text, kind: kind))
                saved.append("new [\(kind.rawValue)] \(text)")
            }
        }
        try? context.save()
        trim(in: context)
        NoteLog.write("learned from \(turns.count) turns: " + (saved.isEmpty ? "nothing kept" : saved.joined(separator: " | ")))
        return saved
    }

    /// Over the cap: the oldest, least-seen notes go first.
    private static func trim(in context: ModelContext) {
        let notes = all(in: context)
        guard notes.count > maxNotes else { return }
        let drop = notes.sorted { ($0.count, $0.lastSeenAt) < ($1.count, $1.lastSeenAt) }.prefix(notes.count - maxNotes)
        drop.forEach { context.delete($0) }
        try? context.save()
    }

    // MARK: Filters

    private static let blocked = [
        "diagnos", "disorder", "depress", "bipolar", "adhd", "autis", "ptsd", "ocd", "cancer", "diabet", "hiv",
        "medicat", "pill", "prescri", "therap", "pregnan", "suicid", "self-harm", "overdose", "addict", "rehab",
        "address", "street", "apartment", "zip", "phone", "email", "password", "salary", "debt", "bank",
        "sexual", "religio", "church", "mosque", "lawsuit", "arrest",
    ]

    /// Short, general, no quotes, no names of people or places, no diagnoses or other sensitive specifics.
    static func clean(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !text.isEmpty, !text.contains("\""), !text.contains("“"), !text.contains("”") else { return nil }
        let lower = text.lowercased()
        guard !blocked.contains(where: { lower.contains($0) }) else { return nil }
        // Learned notes describe the user; they can never carry instructions for Inly SI.
        guard !MemoryNoteRules.isDirective(text) else { return nil }
        guard !text.contains(where: \.isNumber) else { return nil }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var named = false
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, _ in
            if tag == .personalName || tag == .placeName { named = true }
            return !named
        }
        guard !named else { return nil }
        if text.count > maxLength { text = String(text.prefix(maxLength)).trimmingCharacters(in: .whitespaces) }
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    static func similar(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count > 3 })
        }
        let x = words(a), y = words(b)
        guard !x.isEmpty, !y.isEmpty else { return a.lowercased() == b.lowercased() }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.6
    }
}

/// Debug builds only: text log of what learning kept.
nonisolated enum NoteLog {
    static func write(_ line: String) {
        #if DEBUG
        MediaLog.write("[notes] " + line)
        #endif
    }
}
