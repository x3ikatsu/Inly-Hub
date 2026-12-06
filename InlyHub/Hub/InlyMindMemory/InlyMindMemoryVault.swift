// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// App side of Zoey's sealed memory: the InlySealedStore backend, the Spotlight guard, the shared store and chat.
// Planned, not live. Everything goes through InlySealedStore.write / readResult / remove (AES-GCM with the vault key,
// NSFileProtectionComplete), then the file is re-hardened (Complete + excluded from backup). `.mindMemory` is never
// exported by InlyVault.exportOpenedPrefs, never packed by InlyHubBackup.capture, and ignored by InlyHubBackup.apply,
// so no iCloud copy can exist and an old backup can never bring a forgotten item back. No network.

import Foundation
import SwiftData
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
    private var context: ModelContext { InlyStore.container.mainContext }

    func purge(_ items: [InlyMindMemoryItem]) {
        let needles = items.map(\.text).filter { !$0.isEmpty }
        guard !needles.isEmpty else { return }
        let ctx = context
        func has(_ s: String) -> Bool { needles.contains { s.range(of: $0, options: [.caseInsensitive]) != nil } }
        for m in (try? ctx.fetch(FetchDescriptor<ChatMessage>())) ?? [] where has(m.text) { ctx.delete(m) }
        for c in (try? ctx.fetch(FetchDescriptor<ChatSession>())) ?? [] {
            if has(c.title) { c.title = "Chat" }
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
        func has(_ s: String) -> Bool { s.range(of: item.text, options: [.caseInsensitive]) != nil }
        if ((try? ctx.fetch(FetchDescriptor<ChatMessage>())) ?? []).contains(where: { has($0.text) }) { return true }
        if ((try? ctx.fetch(FetchDescriptor<ChatSession>())) ?? []).contains(where: { has($0.title) || has($0.summary) }) { return true }
        if ((try? ctx.fetch(FetchDescriptor<CompanionNote>())) ?? []).contains(where: { has($0.text) }) { return true }
        return ((try? ctx.fetch(FetchDescriptor<MemoryNote>())) ?? []).contains(where: { has($0.text) })
    }

    nonisolated static func dropSentences(_ text: String, matching needles: [String]) -> String {
        InlyMindMemoryErase.dropSentences(text, matching: needles)
    }
}

enum InlyMindMemoryVault {
    static let store: InlyMindMemoryStore = {
        let s = InlyMindMemoryStore(backend: InlyMindMemorySealedBackend())
        s.register(spotlight)
        s.register(history)
        return s
    }()
    private static let spotlight = InlyMindMemorySpotlightGuard()
    private static let history = InlyMindMemoryChatHistoryGuard()

    /// The memory conversation. Swap `chat.classifier` for Research's on-phone model once it passes on the iPhone.
    static let chat = InlyMindMemoryChat(store: store, classifier: InlyMindMemoryRulesClassifier())

    /// "Delete all my data" / account delete. Called from InlyStore.deleteAllUserData.
    @discardableResult
    static func wipe() -> Bool { store.wipe() }

    /// The chat hook (INLY_ADMIN or INLY_ZOEY_CHAT only): a one-line reply, or nil when the message is not about
    /// Zoey's memory. Never contains memory text.
    static func reply(to text: String) -> String? {
        chat.handle(text).line
    }
}
