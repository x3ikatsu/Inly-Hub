// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device state and persistence for the unified LUV house flow.
// Real counts start at 0 (zero fake counts). Persisted locally with .completeFileProtection and backup exclusion.

import Foundation
import Observation

/// A private on-device editorial note / mark attached to a LUV concept plate.
nonisolated struct LuvLookNote: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let look: LuvLook
    var text: String
    let createdAt: Date

    init(id: UUID = UUID(), look: LuvLook, text: String, createdAt: Date = Date()) {
        self.id = id
        self.look = look
        self.text = text
        self.createdAt = createdAt
    }
}

/// Serializable snapshot of LUV house engagement (all real, starting empty / 0).
nonisolated struct LuvHouseSnapshot: Codable, Equatable, Sendable {
    var liked: Set<String> = []
    var saved: Set<String> = []
    var notes: [LuvLookNote] = []
    var pinnedRawValue: String? = nil
}

/// Unified @MainActor store for LUV house likes, saves, notes/marks, chapter filter, and pinned compare plate.
@Observable
@MainActor
final class LuvHouseStore {
    static let shared = LuvHouseStore()

    var selectedChapter: LuvChapter = .all
    var inspectingLook: LuvLook? = nil
    var inspectorDetent: LuvHouseFlowPolicy.InspectorDetent = .half
    var notesSheetLook: LuvLook? = nil

    private(set) var liked: Set<LuvLook> = []
    private(set) var saved: Set<LuvLook> = []
    private(set) var notesByLook: [LuvLook: [LuvLookNote]] = [:]
    private(set) var pinnedLook: LuvLook? = nil

    private let fileURL: URL?

    init(storageURL: URL? = LuvHouseStore.defaultStorageURL()) {
        self.fileURL = storageURL
        load()
    }

    /// Looks visible under the current chapter filter, in canonical Marketing order.
    var visibleLooks: [LuvLook] {
        LuvHouseFlowPolicy.filteredLooks(chapter: selectedChapter, saved: saved)
    }

    /// Real like count (starts at 0).
    func likeCount(for look: LuvLook) -> Int {
        liked.contains(look) ? 1 : 0
    }

    func isLiked(_ look: LuvLook) -> Bool {
        liked.contains(look)
    }

    func toggleLike(_ look: LuvLook) {
        if liked.contains(look) {
            liked.remove(look)
        } else {
            liked.insert(look)
        }
        save()
    }

    /// Real save/bookmark count (starts at 0).
    func saveCount(for look: LuvLook) -> Int {
        saved.contains(look) ? 1 : 0
    }

    func isSaved(_ look: LuvLook) -> Bool {
        saved.contains(look)
    }

    func toggleSave(_ look: LuvLook) {
        if saved.contains(look) {
            saved.remove(look)
        } else {
            saved.insert(look)
        }
        save()
    }

    /// Real notes/marks count for a plate (starts at 0).
    func notes(for look: LuvLook) -> [LuvLookNote] {
        notesByLook[look] ?? []
    }

    func noteCount(for look: LuvLook) -> Int {
        notesByLook[look]?.count ?? 0
    }

    @discardableResult
    func addNote(_ rawText: String, for look: LuvLook) -> LuvLookNote? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = LuvLookNote(look: look, text: trimmed)
        var list = notesByLook[look] ?? []
        list.insert(note, at: 0)
        notesByLook[look] = list
        save()
        return note
    }

    func deleteNote(id: UUID, for look: LuvLook) {
        guard var list = notesByLook[look] else { return }
        list.removeAll { $0.id == id }
        notesByLook[look] = list.isEmpty ? nil : list
        save()
    }

    /// Dock / pin a favorite look above the nav to compare while scrolling.
    func pin(_ look: LuvLook) {
        pinnedLook = look
        save()
    }

    func unpin() {
        pinnedLook = nil
        save()
    }

    func togglePin(_ look: LuvLook) {
        if pinnedLook == look {
            unpin()
        } else {
            pin(look)
        }
    }

    /// Open the unified Look Inspector sheet on a specific plate.
    func openInspector(for look: LuvLook, detent: LuvHouseFlowPolicy.InspectorDetent = .half) {
        inspectingLook = look
        inspectorDetent = detent
    }

    func closeInspector() {
        inspectingLook = nil
    }

    /// Step to the previous or next look in the currently visible stream.
    func stepInspector(delta: Int) {
        guard let current = inspectingLook else { return }
        let list = visibleLooks.isEmpty ? LuvLookbook.pages : visibleLooks
        guard let idx = list.firstIndex(of: current) else { return }
        let nextIdx = (idx + delta + list.count) % list.count
        inspectingLook = list[nextIdx]
    }

    // MARK: - Persistence (.completeFileProtection, excluded from backup)

    private static func defaultStorageURL() -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return dir.appendingPathComponent("InlyHub", isDirectory: true)
            .appendingPathComponent("luv-house-state.json")
    }

    private func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(LuvHouseSnapshot.self, from: data) else {
            return
        }
        liked = Set(snap.liked.compactMap(LuvLook.init(rawValue:)))
        saved = Set(snap.saved.compactMap(LuvLook.init(rawValue:)))
        var grouped: [LuvLook: [LuvLookNote]] = [:]
        for note in snap.notes {
            grouped[note.look, default: []].append(note)
        }
        notesByLook = grouped
        pinnedLook = snap.pinnedRawValue.flatMap(LuvLook.init(rawValue:))
    }

    private func save() {
        guard let url = fileURL else { return }
        let allNotes = notesByLook.values.flatMap { $0 }.sorted { $0.createdAt > $1.createdAt }
        let snap = LuvHouseSnapshot(
            liked: Set(liked.map(\.rawValue)),
            saved: Set(saved.map(\.rawValue)),
            notes: allNotes,
            pinnedRawValue: pinnedLook?.rawValue
        )
        guard let data = try? JSONEncoder().encode(snap) else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(values)
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
    }
}
