// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One History on this iPhone: earlier versions of Memory notes and journal entries, plus notes still inside
// the 30-day forgotten window. Nothing syncs. After that window ends, a forgotten note is not restorable here.

import CoreText
import Foundation
import SwiftData
import SwiftUI
import UIKit

struct InlyNoteVersion: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var savedAt: Date
    /// "note" or "journal". Missing on versions saved before History covered journal entries.
    var kind: String?
    var itemID: String?

    var resolvedKind: String { kind ?? "note" }
}

enum InlyNoteHistory {
    private static let fileName = "inly-note-history.json"
    private static let limitPerNote = 40

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(fileName)
    }

    private static func load() -> [String: [InlyNoteVersion]] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        // History saved before this change: protect it and take it out of backups on the next read.
        harden(fileURL)
        return (try? JSONDecoder().decode([String: [InlyNoteVersion]].self, from: data)) ?? [:]
    }

    private static func save(_ all: [String: [InlyNoteVersion]]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        // Inly Security, Dec 18 2026: Complete protection (unreadable while locked) and no backup.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        Self.harden(fileURL)
    }

    /// Complete protection and excluded from iCloud/computer backups. Best effort and silent.
    static func harden(_ url: URL) {
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(values)
    }

    /// Keeps the text a note had before an edit. Does nothing when the text did not change.
    static func record(noteID: UUID, previousText: String, newText: String) {
        record(key: noteID.uuidString, kind: "note", itemID: noteID.uuidString, previousText: previousText, newText: newText)
    }

    static func recordJournal(entryID: UUID, previousText: String, newText: String) {
        record(key: "journal:" + entryID.uuidString, kind: "journal", itemID: entryID.uuidString, previousText: previousText, newText: newText)
    }

    private static func record(key: String, kind: String, itemID: String, previousText: String, newText: String) {
        let old = previousText.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, old != new else { return }
        var all = load()
        var versions = all[key] ?? []
        versions.insert(InlyNoteVersion(id: UUID(), text: old, savedAt: .now, kind: kind, itemID: itemID), at: 0)
        if versions.count > limitPerNote { versions = Array(versions.prefix(limitPerNote)) }
        all[key] = versions
        save(all)
    }

    static func versions(for noteID: UUID) -> [InlyNoteVersion] {
        load()[noteID.uuidString] ?? []
    }

    /// Every earlier version, newest first. A version of a forgotten note is left out once the 30-day undo has ended.
    static func timeline(in context: ModelContext, now: Date = .now) -> [InlyHistoryItem] {
        let notes = (try? context.fetch(FetchDescriptor<MemoryNote>())) ?? []
        let journals = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        let noteByID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id.uuidString, $0) })
        let journalIDs = Set(journals.map { $0.id.uuidString })

        var items: [InlyHistoryItem] = []
        for (key, versions) in load() {
            for version in versions {
                let kind = version.resolvedKind
                let itemID = version.itemID ?? (key.hasPrefix("journal:") ? String(key.dropFirst("journal:".count)) : key)
                if kind == "journal" {
                    guard journalIDs.contains(itemID) else { continue }
                    items.append(InlyHistoryItem(id: version.id, kind: .journal, itemID: itemID, text: version.text, date: version.savedAt, forgotten: false))
                } else {
                    guard let note = noteByID[itemID] else { continue }
                    if let forgotten = note.forgottenAt, !InlyForgotten.isRecoverable(forgottenAt: forgotten, now: now) { continue }
                    items.append(InlyHistoryItem(id: version.id, kind: .note, itemID: itemID, text: version.text, date: version.savedAt, forgotten: note.forgottenAt != nil))
                }
            }
        }
        for note in MemoryNoteStore.forgotten(in: context, now: now) {
            items.append(InlyHistoryItem(id: note.id, kind: .forgottenNote, itemID: note.id.uuidString, text: note.text, date: note.forgottenAt ?? note.lastConfirmedAt, forgotten: true))
        }
        return items.sorted { $0.date > $1.date }
    }
}

struct InlyHistoryItem: Identifiable, Equatable {
    enum Kind: String {
        case note, journal, forgottenNote
        var title: String {
            switch self {
            case .note: return "Note"
            case .journal: return "Journal"
            case .forgottenNote: return "Deleted note"
            }
        }
    }
    var id: UUID
    var kind: Kind
    var itemID: String
    var text: String
    var date: Date
    var forgotten: Bool
}

/// One-tap export as a PDF or an image, through the system share sheet.
enum InlyNoteExport {
    static func pdfURL(text: String) -> URL? {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Inly-history.pdf")
        let inset = page.insetBy(dx: 54, dy: 54)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 16),
            .foregroundColor: UIColor.black,
            .paragraphStyle: style
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        do {
            try renderer.writePDF(to: url) { ctx in
                let framesetter = CTFramesetterCreateWithAttributedString(attributed)
                var start = 0
                let length = attributed.length
                repeat {
                    ctx.beginPage()
                    let path = CGPath(rect: inset, transform: nil)
                    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: start, length: 0), path, nil)
                    let drawn = CTFrameGetVisibleStringRange(frame)
                    // PDF coordinates start at the bottom; Core Text draws upright in the current context.
                    let cg = ctx.cgContext
                    cg.saveGState()
                    cg.textMatrix = .identity
                    CTFrameDraw(frame, cg)
                    cg.restoreGState()
                    if drawn.length == 0 { break }
                    start += drawn.length
                } while start < length
            }
            // Inly Security, Dec 18 2026: the PDF renderer takes no write options, so protect afterwards.
            InlyNoteHistory.harden(url)
            return url
        } catch {
            return nil
        }
    }

    static func imageURL(text: String) -> URL? {
        let width: CGFloat = 1170
        let inset: CGFloat = 72
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 6
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 34),
            .foregroundColor: UIColor.white,
            .paragraphStyle: style
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let bounds = attributed.boundingRect(with: CGSize(width: width - inset * 2, height: 20000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let height = max(ceil(bounds.height) + inset * 2, 400)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let image = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            attributed.draw(with: CGRect(x: inset, y: inset, width: width - inset * 2, height: height - inset * 2), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        guard let data = image.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Inly-history.png")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            InlyNoteHistory.harden(url)
            return url
        } catch {
            return nil
        }
    }
}

enum InlyHistoryRestore {
    static func apply(_ item: InlyHistoryItem, in context: ModelContext) {
        guard let id = UUID(uuidString: item.itemID) else { return }
        switch item.kind {
        case .forgottenNote:
            let notes = (try? context.fetch(FetchDescriptor<MemoryNote>())) ?? []
            if let note = notes.first(where: { $0.id == id }), InlyForgotten.isRecoverable(forgottenAt: note.forgottenAt, now: .now) {
                MemoryNoteStore.restore(note, in: context)
            }
        case .note:
            let notes = (try? context.fetch(FetchDescriptor<MemoryNote>())) ?? []
            guard let note = notes.first(where: { $0.id == id }) else { return }
            if let forgotten = note.forgottenAt, !InlyForgotten.isRecoverable(forgottenAt: forgotten, now: .now) { return }
            if note.forgottenAt != nil { MemoryNoteStore.restore(note, in: context) }
            MemoryNoteStore.update(note, text: item.text, in: context)
        case .journal:
            let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
            guard let entry = entries.first(where: { $0.id == id }) else { return }
            InlyNoteHistory.recordJournal(entryID: entry.id, previousText: entry.text, newText: item.text)
            entry.text = item.text
            try? context.save()
        }
    }
}
