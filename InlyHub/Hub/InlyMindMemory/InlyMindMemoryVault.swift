// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// App side of Zoey's sealed memory: the InlySealedStore backend, the Spotlight guard, the shared store and chat.
// Planned, not live. Everything goes through InlySealedStore.write / readResult / remove (AES-GCM with the vault key,
// NSFileProtectionComplete), then the file is re-hardened (Complete + excluded from backup). `.mindMemory` is never
// exported by InlyVault.exportOpenedPrefs, never packed by InlyHubBackup.capture, and ignored by InlyHubBackup.apply,
// so no iCloud copy can exist and an old backup can never bring a forgotten item back. No network.

import Foundation
import SwiftData
import SQLite3
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

final class InlyMindMemorySealedBackend: InlyMindMemoryBackend {
    private var folder: URL { InlySealedStore.fileURL(.mindMemory).deletingLastPathComponent() }

    func read() -> InlyMindMemoryRead {
        switch InlySealedStore.readResult(.mindMemory) {
        case .data(let d): return .data(d)
        case .missing: return .missing
        case .unavailable: return .unavailable
        }
    }

    func write(_ plain: Data) -> Bool {
        guard InlySealedStore.write(.mindMemory, data: plain) else { return false }
        InlyMindMemoryFileProtection().harden(InlySealedStore.fileURL(.mindMemory))
        // A quarantined copy (moved aside after a failed check) may still hold items the user has since forgotten.
        // Other sealed stores keep theirs; this one may not keep anything the user did not ask it to keep.
        return removeQuarantined()
    }

    /// The sealed file, any legacy pair, and any quarantined copy InlySealedStore moved aside.
    func remove() -> Bool {
        let removed = InlySealedStore.remove(.mindMemory)
        return removeQuarantined() && removed
    }

    private func removeQuarantined() -> Bool {
        let fm = FileManager.default
        var ok = true
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix("quarantine-\(InlyMindMemoryRules.storeName)-") {
            do { try fm.removeItem(at: item) } catch { ok = false }
        }
        return ok
    }

    func ownedFiles() -> [URL] {
        guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { $0 as? URL }.filter { $0.path.contains(InlyMindMemoryRules.storeName) }
    }
}

/// Zoey's memories are never given to Spotlight (no CSSearchableItem, no searchable NSUserActivity). As a guard, every
/// forget also deletes this domain from the app's index, so even a future mistake can not outlive a forget.
final class InlyMindMemorySpotlightGuard: InlyMindMemoryDerivedCopy {
    static let domain = "com.inly.hub.mindMemory"
    var surfaceName: String { "Spotlight" }

    func purge(_ items: [InlyMindMemoryItem]) { deindex() }
    func purgeAll() { deindex() }
    /// Nothing is ever indexed, so nothing can be retained.
    func retains(_ item: InlyMindMemoryItem) -> Bool { false }

    private func deindex() {
        #if canImport(CoreSpotlight)
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domain]) { _ in }
        #endif
    }
}

/// Copies of a memory's words that can exist outside the sealed file: the user's own "remember that …" line in the
/// chat, a chat's title or rolling summary, and a learned / Memory note made from the same words by the older path.
/// Every forget hard-deletes those rows (never a soft delete), rewrites the summary and title, and saves, so nothing in
/// SwiftData or the next optional iCloud backup capture still holds the words. SwiftData has no secure-delete or
/// vacuum switch, so freed SQLite pages are reused by SQLite rather than zeroed; the file stays Complete-protected and
/// out of device backups (InlyFileProtection.protectStores). The sealed memory itself never touches SQLite.
final class InlyMindMemoryChatHistoryGuard: InlyMindMemoryDerivedCopy {
    var surfaceName: String { "chat history (SwiftData)" }
    private let contextProvider: () -> ModelContext
    private var context: ModelContext { contextProvider() }

    /// The app uses the main store; the XCTest passes an in-memory container's context.
    init(context: @escaping () -> ModelContext = { InlyStore.container.mainContext }) {
        contextProvider = context
    }

    func purge(_ items: [InlyMindMemoryItem]) {
        let needles = items.map(\.text).filter { !InlyMindMemoryErase.normalize($0).isEmpty }
        guard !needles.isEmpty else { return }
        let ctx = context
        func has(_ s: String) -> Bool { needles.contains { InlyMindMemoryErase.contains(s, $0) } }
        for m in (try? ctx.fetch(FetchDescriptor<ChatMessage>())) ?? [] where has(m.text) { ctx.delete(m) }
        for c in (try? ctx.fetch(FetchDescriptor<ChatSession>())) ?? [] {
            if needles.contains(where: { InlyMindMemoryErase.titleMatches(c.title, $0) }) { c.title = "Chat" }
            if has(c.summary) { c.summary = Self.dropSentences(c.summary, matching: needles) }
        }
        for n in (try? ctx.fetch(FetchDescriptor<CompanionNote>())) ?? [] where has(n.text) { ctx.delete(n) }
        for n in (try? ctx.fetch(FetchDescriptor<MemoryNote>())) ?? [] where has(n.text) { ctx.delete(n) }
        for legacy in (try? ctx.fetch(FetchDescriptor<CompanionMemory>())) ?? [] where has(legacy.summary) {
            legacy.summary = Self.dropSentences(legacy.summary, matching: needles)
        }
        try? ctx.save()
    }

    func purgeAll() {}

    func retains(_ item: InlyMindMemoryItem) -> Bool {
        let ctx = context
        func has(_ s: String) -> Bool { InlyMindMemoryErase.contains(s, item.text) }
        if ((try? ctx.fetch(FetchDescriptor<ChatMessage>())) ?? []).contains(where: { has($0.text) }) { return true }
        if ((try? ctx.fetch(FetchDescriptor<ChatSession>())) ?? []).contains(where: { InlyMindMemoryErase.titleMatches($0.title, item.text) || has($0.summary) }) { return true }
        if ((try? ctx.fetch(FetchDescriptor<CompanionNote>())) ?? []).contains(where: { has($0.text) }) { return true }
        if ((try? ctx.fetch(FetchDescriptor<CompanionMemory>())) ?? []).contains(where: { has($0.summary) }) { return true }
        return ((try? ctx.fetch(FetchDescriptor<MemoryNote>())) ?? []).contains(where: { has($0.text) })
    }

    nonisolated static func dropSentences(_ text: String, matching needles: [String]) -> String {
        InlyMindMemoryErase.dropSentences(text, matching: needles)
    }
}

/// A real sqlite3 connection to the chat / notes store, for the checkpoint and vacuum after a forget. Short busy
/// timeout so it never waits long; SwiftData keeps its own connections open, and WAL lets both coexist.
nonisolated final class InlyMindMemorySQLiteLive: InlyMindMemorySQLiteConnection {
    private var db: OpaquePointer?

    init?(path: String) {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        sqlite3_busy_timeout(db, 300)
    }

    deinit { sqlite3_close(db) }

    func query(_ sql: String) -> [Int]? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return (0..<sqlite3_column_count(stmt)).map { Int(sqlite3_column_int64(stmt, $0)) }
    }

    func exec(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }
}

enum InlyMindMemoryVault {
    static let store: InlyMindMemoryStore = {
        let s = InlyMindMemoryStore(backend: InlyMindMemorySealedBackend())
        s.register(spotlight)
        s.register(history)
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        // Last, so it runs after the SwiftData hard delete above was saved.
        s.register(afterForget)
        #endif
        return s
    }()
    private static let scrubMarker = InlyMindMemoryScrubMarker()

    /// Flags owed to the SQLite store, and (Hub only: Admin has no iCloud backup) to the iCloud copy.
    private static var markers: [InlyMindMemoryPendingMarker] {
        #if !INLY_ADMIN && INLY_ZOEY_CHAT
        return [scrubMarker, InlyHubBackup.PendingMemoryPurgeMarker()]
        #else
        return [scrubMarker]
        #endif
    }

    private static let afterForget = InlyMindMemoryAfterForget(markers: InlyMindMemoryVault.markers) { InlyMindMemoryVault.finishPending(markFirst: true) }

    /// Something was forgotten outside the chat (Settings Memory delete in a build with Zoey's chat). Same follow-up.
    static func noteDeletedElsewhere() {
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        afterForget.owe()
        #endif
    }

    /// Finishes what a forget owes: the SQLite checkpoint and vacuum (off the main thread, no UI wait), and the iCloud
    /// copy. Also called on launch, so an offline phone or a busy database is finished next time.
    static func finishPending(markFirst: Bool = false) {
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        #if !INLY_ADMIN && INLY_ZOEY_CHAT
        if markFirst { InlyHubBackup.noteMemoryForgotten() }
        Task { @MainActor in await InlyHubBackup.purgeStaleCopy(in: InlyStore.container.mainContext) }
        #endif
        startScrubIfOwed()
        #endif
    }

    /// Launch: starts the SQLite scrub and AWAITS the iCloud purge. The caller restores only after this returns.
    @MainActor
    static func finishPendingAndWait() async {
        #if INLY_ADMIN || INLY_ZOEY_CHAT
        startScrubIfOwed()
        #if !INLY_ADMIN && INLY_ZOEY_CHAT
        await InlyHubBackup.purgeStaleCopy(in: InlyStore.container.mainContext)
        #endif
        #endif
    }

    #if INLY_ADMIN || INLY_ZOEY_CHAT
    private static func startScrubIfOwed() {
        guard scrubMarker.isSet() else { return }
        let path = InlyStore.container.configurations.first?.url.path
        Task.detached(priority: .utility) {
            guard let path, let conn = InlyMindMemorySQLiteLive(path: path) else { return }
            if InlyMindMemorySQLiteScrub.run(conn).isDone { InlyMindMemoryScrubMarker().set(false) }
        }
    }
    #endif
    private static let spotlight = InlyMindMemorySpotlightGuard()
    private static let history = InlyMindMemoryChatHistoryGuard()

    /// The memory conversation. Default on-phone model is Research's lr-v4b; lr-v2 stays available and unchanged.
    static let chat = InlyMindMemoryChat(store: store, classifier: InlyMindMemoryLRClassifier.bundled(.v4b))

    /// "Delete all my data" / account delete. Called from InlyStore.deleteAllUserData.
    @discardableResult
    static func wipe() -> Bool { store.wipe() }

    /// The chat hook (INLY_ADMIN or INLY_ZOEY_CHAT only): a one-line reply, or nil when the message is not about
    /// Zoey's memory. Never contains memory text.
    static func reply(to text: String) -> String? {
        chat.handle(text).line
    }

    static func isMemoryTurn(_ text: String) -> Bool { chat.isMemoryTurn(text) }
}
