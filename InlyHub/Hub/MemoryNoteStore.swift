// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Durable, confirm-only memory notes. Stored on this iPhone only.

import Foundation
import SwiftData

@Model
final class MemoryNote {
    @Attribute(.unique) var id: UUID
    var text: String
    /// "chat:<session>:<message>" or "journal:<id>"
    var sourceRef: String
    var createdAt: Date
    var lastConfirmedAt: Date
    /// When this note was forgotten. Nil while it is still in Memory. Public Hub only.
    var forgottenAt: Date? = nil

    init(id: UUID = UUID(), text: String, sourceRef: String, createdAt: Date = .now, lastConfirmedAt: Date? = nil, forgottenAt: Date? = nil) {
        self.id = id
        self.text = MemoryNoteRules.cleanText(text)
        self.sourceRef = sourceRef
        self.createdAt = createdAt
        self.lastConfirmedAt = lastConfirmedAt ?? createdAt
        self.forgottenAt = forgottenAt
    }

    var isStale: Bool { MemoryNoteRules.isStale(lastConfirmedAt: lastConfirmedAt) }
    var sourceLabel: String { MemoryNoteRules.displaySource(sourceRef) }
}

enum MemoryNoteStore {
    static func all(in context: ModelContext) -> [MemoryNote] {
        let active = FetchDescriptor<MemoryNote>(
            predicate: #Predicate { $0.forgottenAt == nil },
            sortBy: [SortDescriptor(\.lastConfirmedAt, order: .reverse)]
        )
        return (try? context.fetch(active)) ?? []
    }

    static func forgotten(in context: ModelContext, now: Date = .now) -> [MemoryNote] {
        fetched(in: context).filter { InlyForgotten.isRecoverable(forgottenAt: $0.forgottenAt, now: now) }
    }

    static func markedForgotten(in context: ModelContext) -> [MemoryNote] {
        fetched(in: context).filter { $0.forgottenAt != nil }
    }

    static func exportAll(in context: ModelContext) -> [InlyBackupMemory] {
        fetched(in: context).map { InlyBackupMemory(id: $0.id.uuidString, text: $0.text, forgottenAt: $0.forgottenAt) }
    }

    static func restore(_ note: MemoryNote, in context: ModelContext) {
        note.forgottenAt = nil
        note.lastConfirmedAt = .now
        try? context.save()
    }

    private static func fetched(in context: ModelContext) -> [MemoryNote] {
        (try? context.fetch(FetchDescriptor<MemoryNote>(sortBy: [SortDescriptor(\.lastConfirmedAt, order: .reverse)]))) ?? []
    }

    static func stale(in context: ModelContext) -> [MemoryNote] {
        all(in: context).filter(\.isStale)
    }

    static func save(text: String, sourceRef: String, in context: ModelContext) -> MemoryNote {
        let cleaned = MemoryNoteRules.cleanText(text)
        // If the same text already exists, confirm it again instead of duplicating.
        if let existing = all(in: context).first(where: { $0.text.compare(cleaned, options: [.caseInsensitive]) == .orderedSame }) {
            existing.lastConfirmedAt = .now
            if existing.sourceRef.isEmpty { existing.sourceRef = sourceRef }
            try? context.save()
            return existing
        }
        let note = MemoryNote(text: cleaned, sourceRef: sourceRef)
        context.insert(note)
        try? context.save()
        return note
    }

    static func confirm(_ note: MemoryNote, in context: ModelContext) {
        note.lastConfirmedAt = .now
        try? context.save()
    }

    static func update(_ note: MemoryNote, text: String, in context: ModelContext) {
        let cleaned = MemoryNoteRules.cleanText(text)
        InlyNoteHistory.record(noteID: note.id, previousText: note.text, newText: cleaned)
        note.text = cleaned
        note.lastConfirmedAt = .now
        try? context.save()
    }

    /// Public Hub keeps the 30-day restore window (live privacy copy and Recently forgotten describe it). Builds with
    /// Zoey's chat (INLY_ADMIN or INLY_ZOEY_CHAT) use the same immediate hard delete as "forget that".
    static func delete(_ note: MemoryNote, in context: ModelContext) {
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
}
