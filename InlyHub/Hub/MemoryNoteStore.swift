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

    init(id: UUID = UUID(), text: String, sourceRef: String, createdAt: Date = .now, lastConfirmedAt: Date? = nil) {
        self.id = id
        self.text = MemoryNoteRules.cleanText(text)
        self.sourceRef = sourceRef
        self.createdAt = createdAt
        self.lastConfirmedAt = lastConfirmedAt ?? createdAt
    }

    var isStale: Bool { MemoryNoteRules.isStale(lastConfirmedAt: lastConfirmedAt) }
    var sourceLabel: String { MemoryNoteRules.displaySource(sourceRef) }
}

enum MemoryNoteStore {
    static func all(in context: ModelContext) -> [MemoryNote] {
        let rows = (try? context.fetch(FetchDescriptor<MemoryNote>(sortBy: [SortDescriptor(\.lastConfirmedAt, order: .reverse)]))) ?? []
        return rows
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
        note.text = MemoryNoteRules.cleanText(text)
        note.lastConfirmedAt = .now
        try? context.save()
    }

    static func delete(_ note: MemoryNote, in context: ModelContext) {
        context.delete(note)
        try? context.save()
    }
}
