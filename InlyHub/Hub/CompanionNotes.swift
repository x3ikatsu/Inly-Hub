// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import NaturalLanguage
import SwiftData

/// What a note is about.
nonisolated enum NoteKind: String, Codable, Sendable, CaseIterable {
    case preference, topic, whatHelped

    var label: String {
        switch self {
        case .preference: return String(localized: "Preference")
        case .topic: return String(localized: "Comes up often")
        case .whatHelped: return String(localized: "What helped")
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

/// Keeps notes the person already has. This build does not summarize chats into new notes.
enum NoteKeeper {
    static let maxNotes = 30
    static let maxLength = 80
    /// Notes put into the instructions (the most-seen, most-recent first).
    static let maxInjected = 12
    private static let pausedKey = InlySettingsKey.learningPaused.rawValue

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
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        context.delete(note)
        #else
        note.forgottenAt = .now
        #endif
        try? context.save()
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        // Hard delete: finish the SQLite checkpoint / vacuum and the iCloud copy, same as "forget that".
        InlyMindMemoryVault.noteDeletedElsewhere()
        #endif
    }

    /// Public: the notes are deleted now, including ones already marked forgotten.
    /// Admin keeps its own immediate delete. Forgetting one note still uses the 30-day window.
    @discardableResult
    static func clearAll(in context: ModelContext) -> Bool {
        #if INLY_ADMIN
        try? context.delete(model: CompanionNote.self)
        try? context.save()
        return true
        #else
        guard InlyDataErase.clearsLearningNotesImmediately else { return false }
        do {
            try context.delete(model: CompanionNote.self)
            try context.save()
            return try context.fetchCount(FetchDescriptor<CompanionNote>()) == 0
        } catch {
            return false
        }
        #endif
    }

    /// This build does not summarize a chat into new notes. Existing notes stay.
    @discardableResult
    static func learn(from turns: [CompanionTurn], in context: ModelContext) async -> [String] {
        _ = context
        guard !isPaused, turns.contains(where: { $0.role == .me }) else { return [] }
        return []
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
