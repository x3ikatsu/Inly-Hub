// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Zoey's sealed memory ("what do you remember about me" / "forget that"). Planned per
// /workspace/inly/security/ZOEY-MEMORY-PRIVACY-SPEC-2026-11-29.md. Not live: compiled into the chat path only with
// INLY_ADMIN or INLY_ZOEY_CHAT, and public Hub does not claim it works.
//
// Ry's standing data rule, which this file exists to keep:
//  - one small sealed file on this iPhone (in the app: InlySealedStore `.mindMemory`, AES-GCM with the vault key);
//  - written with NSFileProtectionComplete and excluded from every backup, re-hardened after every write;
//  - never synced, uploaded, logged, indexed by Spotlight or put in SwiftData / SQLite;
//  - "forget" is a HARD delete: the file is rewritten without the item (or removed when empty), leftovers of the same
//    store (quarantined copies, old pairs, temp files) are removed, and every derived copy registered here is purged
//    before forget returns. No soft delete, no 30-day hold, no "Recently forgotten";
//  - wiped with "Delete all my data" / account delete.
// No cache: every read opens the sealed file, so nothing stale can outlive a forget. No index: matching for
// "forget the thing about X" is computed from the store on demand and never written down.
// Pure Foundation, so the rules are tested on Linux (Tools/HubSuite) and iOS alike. No network.

import Foundation

/// One thing Zoey keeps about the user. Text only, as the user said it (cleaned), never a model's guess.
nonisolated struct InlyMindMemoryItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var text: String
    let createdAt: Date

    init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

/// The whole sealed file. Store order is the order the user told her things.
nonisolated struct InlyMindMemoryLedger: Codable, Equatable, Sendable {
    static let currentVersion = 1
    var version = InlyMindMemoryLedger.currentVersion
    var items: [InlyMindMemoryItem] = []
}

/// What a read of the sealed file found. `.unavailable` means it is there but can not be opened right now (locked
/// iPhone, Keychain not answering): never treated as empty and never written over.
nonisolated enum InlyMindMemoryRead: Equatable, Sendable {
    case data(Data)
    case missing
    case unavailable
}

/// Where the sealed bytes live. In the app: `InlyMindMemorySealedBackend` (thin wrapper over InlySealedStore). On
/// Linux tests: `InlyMindMemoryFileBackend`, the same layout with an injected sealer.
protocol InlyMindMemoryBackend: AnyObject {
    func read() -> InlyMindMemoryRead
    /// Seal, write atomically with complete protection, then exclude from backup. False writes nothing new.
    func write(_ plain: Data) -> Bool
    /// Removes the sealed file and every leftover of this store (quarantined copies, legacy pairs, temp files).
    func remove() -> Bool
    /// Every file on disk that belongs to this store, for the erase audit. Never read for display.
    func ownedFiles() -> [URL]
}

/// Anything that may hold a copy of, or a pointer to, a memory: the conversation's "that" referent and pending
/// confirm, a model context, Spotlight. Purged synchronously inside every forget.
protocol InlyMindMemoryDerivedCopy: AnyObject {
    var surfaceName: String { get }
    func purge(_ items: [InlyMindMemoryItem])
    func purgeAll()
    /// True while this surface still holds the item (by id or by text). Used by the erase audit.
    func retains(_ item: InlyMindMemoryItem) -> Bool
    /// "Forget everything": the items, then the rest. A surface that does one pass for both overrides it.
    func purgeEverything(_ items: [InlyMindMemoryItem])
}

extension InlyMindMemoryDerivedCopy {
    func purgeEverything(_ items: [InlyMindMemoryItem]) { purge(items); purgeAll() }
}

/// Complete protection + no backup for one file or folder.
protocol InlyMindMemoryFileGuard {
    func harden(_ url: URL)
}

/// The real guard: NSFileProtectionComplete and `isExcludedFromBackup = true`. Best effort and silent.
nonisolated struct InlyMindMemoryFileProtection: InlyMindMemoryFileGuard, Sendable {
    init() {}
    func harden(_ url: URL) {
        #if canImport(Darwin)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(values)
    }

    static func isCompleteProtected(_ url: URL) -> Bool? {
        #if canImport(Darwin)
        let level = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.protectionKey] as? FileProtectionType
        return level.map { $0 == .complete }
        #else
        return nil
        #endif
    }

    static func isExcludedFromBackup(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    }
}

nonisolated enum InlyMindMemoryRules {
    /// The sealed store's file stem (InlySealedStore.Name.mindMemory).
    static let storeName = "mindMemory"
    static let maxItems = 200
    static let maxTextLength = 280

    /// Trim, collapse spaces, drop a trailing period, cap the length. Empty means nothing to keep.
    static func clean(_ raw: String) -> String {
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        var t = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: " .!,;:\"'"))
        if t.count > maxTextLength { t = String(t.prefix(maxTextLength)) }
        return t
    }
}

/// Zoey's memory: list, remember, hard forget, wipe. In the app this runs on the main actor (default isolation).
final class InlyMindMemoryStore {
    let backend: InlyMindMemoryBackend
    private var sinks: [InlyMindMemoryDerivedCopy] = []

    init(backend: InlyMindMemoryBackend) {
        self.backend = backend
    }

    /// Registers a surface that may hold derived copies, so every forget purges it too.
    func register(_ sink: InlyMindMemoryDerivedCopy) {
        guard !sinks.contains(where: { $0 === sink }) else { return }
        sinks.append(sink)
    }

    var derivedSurfaces: [String] { sinks.map(\.surfaceName) }

    enum Loaded: Equatable {
        case ledger(InlyMindMemoryLedger)
        case unavailable
    }

    func load() -> Loaded {
        switch backend.read() {
        case .missing: return .ledger(InlyMindMemoryLedger())
        case .unavailable: return .unavailable
        case .data(let data):
            guard let ledger = try? JSONDecoder().decode(InlyMindMemoryLedger.self, from: data),
                  ledger.version == InlyMindMemoryLedger.currentVersion else { return .unavailable }
            return .ledger(ledger)
        }
    }

    enum ListResult: Equatable {
        case items([InlyMindMemoryItem])
        case unavailable
    }

    /// "What do you remember about me": exactly what is in the sealed file, in store order. Nothing invented.
    func list() -> ListResult {
        switch load() {
        case .ledger(let l): return .items(l.items)
        case .unavailable: return .unavailable
        }
    }

    enum RememberResult: Equatable {
        case saved(InlyMindMemoryItem)
        case alreadyKept(InlyMindMemoryItem)
        case empty
        case full
        case unavailable
        case failed
    }

    func remember(_ raw: String, now: Date = Date()) -> RememberResult {
        let text = InlyMindMemoryRules.clean(raw)
        guard !text.isEmpty else { return .empty }
        guard case .ledger(var ledger) = load() else { return .unavailable }
        if let same = ledger.items.first(where: { $0.text.compare(text, options: [.caseInsensitive]) == .orderedSame }) {
            return .alreadyKept(same)
        }
        guard ledger.items.count < InlyMindMemoryRules.maxItems else { return .full }
        let item = InlyMindMemoryItem(text: text, createdAt: now)
        ledger.items.append(item)
        return persist(ledger) ? .saved(item) : .failed
    }

    enum ForgetResult: Equatable {
        case forgot([InlyMindMemoryItem])
        case notFound
        case unavailable
        case failed
    }

    /// Hard delete. The sealed file is rewritten without the items (removed when nothing is left), leftovers are
    /// removed, and every derived surface is purged before this returns.
    func forget(ids: Set<UUID>) -> ForgetResult {
        guard case .ledger(var ledger) = load() else { return .unavailable }
        let gone = ledger.items.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return .notFound }
        ledger.items.removeAll { ids.contains($0.id) }
        guard persist(ledger) else { return .failed }
        for sink in sinks { sink.purge(gone) }
        return .forgot(gone)
    }

    /// "Forget everything" after the user confirmed. Same hard delete for every item.
    func forgetAll() -> ForgetResult {
        guard case .ledger(let ledger) = load() else { return .unavailable }
        guard backend.remove() else { return .failed }
        for sink in sinks { sink.purgeEverything(ledger.items) }
        return .forgot(ledger.items)
    }

    /// Account delete / "Delete all my data". Removes the file even when it can not be opened right now.
    @discardableResult
    func wipe() -> Bool {
        let ok = backend.remove()
        for sink in sinks { sink.purgeAll() }
        return ok
    }

    /// Where an item would still be found after a forget: the opened store, the raw bytes of every file this store
    /// owns, and every registered derived surface. Empty means erased.
    func audit(_ item: InlyMindMemoryItem) -> [String] {
        var found: [String] = []
        if case .ledger(let l) = load(), l.items.contains(where: { $0.id == item.id || $0.text == item.text }) {
            found.append("sealed store")
        }
        let needles = [Data(item.text.utf8), Data(item.id.uuidString.utf8)]
        for file in backend.ownedFiles() {
            guard let bytes = try? Data(contentsOf: file) else { continue }
            if needles.contains(where: { bytes.range(of: $0) != nil }) { found.append("file \(file.lastPathComponent)") }
        }
        for sink in sinks where sink.retains(item) { found.append(sink.surfaceName) }
        return found
    }

    private func persist(_ ledger: InlyMindMemoryLedger) -> Bool {
        if ledger.items.isEmpty { return backend.remove() }
        guard let data = try? JSONEncoder().encode(ledger) else { return false }
        return backend.write(data)
    }
}

/// Seals and opens the bytes of the file. In the app: InlySealedCrypto with the vault key (inside InlySealedStore).
protocol InlyMindMemorySealer {
    func seal(_ plain: Data) -> Data?
    func open(_ box: Data) -> Data?
}

/// The sealed store's on-disk layout without the app's vault: `<dir>/mindMemory.sealed`, atomic writes with
/// complete protection, hardened after every write. Used by the Linux suite and by previews; the app uses
/// `InlyMindMemorySealedBackend`, which goes through InlySealedStore.write / readResult / remove.
final class InlyMindMemoryFileBackend: InlyMindMemoryBackend {
    let directory: URL
    let sealer: InlyMindMemorySealer
    let fileGuard: InlyMindMemoryFileGuard

    init(directory: URL, sealer: InlyMindMemorySealer, fileGuard: InlyMindMemoryFileGuard = InlyMindMemoryFileProtection()) {
        self.directory = directory
        self.sealer = sealer
        self.fileGuard = fileGuard
    }

    var fileURL: URL { directory.appendingPathComponent(InlyMindMemoryRules.storeName + ".sealed") }

    func read() -> InlyMindMemoryRead {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .missing }
        guard let box = try? Data(contentsOf: fileURL), let plain = sealer.open(box) else { return .unavailable }
        return .data(plain)
    }

    func write(_ plain: Data) -> Bool {
        guard let box = sealer.seal(plain) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            fileGuard.harden(directory)
            #if canImport(Darwin)
            try box.write(to: fileURL, options: [.atomic, .completeFileProtection])
            #else
            try box.write(to: fileURL, options: .atomic)
            #endif
        } catch { return false }
        fileGuard.harden(fileURL)
        // Same rule as the app backend: no quarantined or older copy of this store outlives a write.
        let fm = FileManager.default
        var ok = true
        for item in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.contains(InlyMindMemoryRules.storeName) && item.lastPathComponent != fileURL.lastPathComponent {
            do { try fm.removeItem(at: item) } catch { ok = false }
        }
        return ok
    }

    func remove() -> Bool {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return true }
        var ok = true
        for item in items where item.lastPathComponent.contains(InlyMindMemoryRules.storeName) {
            do { try fm.removeItem(at: item) } catch { ok = false }
        }
        return ok && !fm.fileExists(atPath: fileURL.path)
    }

    /// Every file under the folder, recursively (the audit scans all of them, not only the ones we expect).
    func ownedFiles() -> [URL] {
        guard let e = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { $0 as? URL }.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
        }
    }
}

/// Pure text helpers for erasing a memory's words from derived text (chat lines, summaries, titles, notes).
/// Matching ignores case, runs of spaces / tabs / line breaks, and curly versus straight apostrophes, and is
/// word-boundary: a short memory like "hi" or "jazz" never hits a line that only mentions the word or contains those
/// letters ("this", "jazzy"). Tokens are Unicode-aware (letters, numbers, apostrophes).
nonisolated enum InlyMindMemoryErase {
    /// Lower-cased, apostrophes straightened, emoji/text variation selectors (U+FE0F / U+FE0E) dropped so
    /// ❤ and ❤️ (and ☺ / ☺️, 👍 / 👍️) compare equal, every run of whitespace (including newlines and
    /// no-break spaces) one space. The keycap combiner U+20E3 is kept, so 1️⃣ does not become the bare digit 1.
    static func normalize(_ s: String) -> String {
        // Strip selectors at the scalar level: String.replacingOccurrences cannot see U+FE0F
        // in the middle of a grapheme (keycaps, a skin tone after VS16).
        let folded = s.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        let stripped = String(folded.unicodeScalars.filter { $0 != "\u{FE0F}" && $0 != "\u{FE0E}" })
        return stripped
            .split(whereSeparator: { $0.isWhitespace || $0 == "\u{00A0}" })
            .joined(separator: " ")
    }

    /// A single token shorter than this (Character count, Unicode-aware) is too unspecific to match inside a longer
    /// line or title. "hi" and "cat" are short; "jazz" (4) is not.
    static let shortTokenLimit = 4

    /// Remember / forget lead-ins, longest first, so "remember that hi" can still match a short memory of "hi"
    /// (the user's own cue line) without matching "say hi later".
    static let leadingCues: [String] = [
        "don't forget that", "dont forget that", "keep in mind that", "stop remembering", "please remember",
        "please forget", "remember that", "remember this:", "remember this", "forget that", "forget this",
        "don't remember", "unremember", "remember:", "remember", "forget",
    ].sorted { $0.count > $1.count }

    /// Maximal runs of letters, numbers or apostrophes, after normalize. "café", "don't" and "你好" are each one token.
    /// Emoji and symbols are not tokens: an emoji-only memory is handled by exact equality in `contains`.
    static func tokens(_ s: String) -> [String] {
        normalize(s).split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
    }

    /// True when the memory is one token under `shortTokenLimit` characters.
    static func isShortMemory(_ needle: String) -> Bool {
        let t = tokens(needle)
        return t.count == 1 && t[0].count < shortTokenLimit
    }

    /// Drops one leading remember/forget cue so the user's own "remember that hi" / "forget hi" line still matches.
    static func strippingLeadingCue(_ s: String) -> String {
        let t = normalize(s)
        for cue in leadingCues {
            let c = normalize(cue)
            guard !c.isEmpty, t.hasPrefix(c) else { continue }
            let rest = t.dropFirst(c.count)
            if rest.isEmpty { return "" }
            if rest.first?.isWhitespace == true || c.hasSuffix(":") { return rest.trimmingCharacters(in: .whitespaces) }
        }
        return t
    }

    /// True when `haystack` holds `needle` as a contiguous token sequence, not as a substring of a longer word.
    /// A short memory (one token under 4 characters) matches only a whole line or whole title (after a leading cue).
    /// An emoji- or symbol-only memory (no letter/number tokens) matches only by exact normalized equality after the
    /// same cue strip, so "remember that 😊" is deleted and a longer line that merely contains the symbol is not.
    /// An empty or whitespace-only needle never matches.
    static func contains(_ haystack: String, _ needle: String) -> Bool {
        let n = normalize(needle)
        guard !n.isEmpty else { return false }
        let nTok = tokens(needle)
        if nTok.isEmpty { return strippingLeadingCue(haystack) == n }
        if isShortMemory(needle) { return tokens(strippingLeadingCue(haystack)) == nTok }
        return hasTokenSequence(tokens(haystack), nTok)
    }

    static func hasTokenSequence(_ haystack: [String], _ needle: [String]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        let last = haystack.count - needle.count
        for i in 0...last where haystack[i..<(i + needle.count)].elementsEqual(needle) { return true }
        return false
    }

    /// What `ChatSession.title(from:)` keeps: the first line, cut at this many characters.
    static let titleLimit = 80

    /// A chat title is the first line of the first message, cut at 80 characters. It matches only when
    ///  - it holds all of the words as whole tokens (same rule as chat lines and notes), or
    ///  - it was cut at the limit and is the start of the memory's first line, or of "remember that " + that line.
    /// A chat that merely opens with the same few words is NOT a match, and neither is a short title that happens to
    /// be the start of the memory (it was not cut, so it is not that line). A short memory never uses the cut rule
    /// to retitle a longer chat.
    static func titleMatches(_ title: String, _ needle: String) -> Bool {
        let n = normalize(needle), t = normalize(title)
        guard !n.isEmpty, !t.isEmpty else { return false }
        if contains(title, needle) { return true }
        guard !isShortMemory(needle), title.count >= titleLimit else { return false }
        let firstLine = normalize(needle.components(separatedBy: .newlines).first(where: { !normalize($0).isEmpty }) ?? needle)
        return firstLine.hasPrefix(t) || ("remember that " + firstLine).hasPrefix(t)
    }

    /// Removes every sentence that holds any of the needles (whitespace and case tolerant). Other sentences stay as they were.
    static func dropSentences(_ text: String, matching needles: [String]) -> String {
        let wanted = needles.filter { !normalize($0).isEmpty }
        guard !wanted.isEmpty else { return text }
        var kept: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "." || ch == "!" || ch == "?" {
                kept.append(current); current = ""
            }
        }
        if !current.isEmpty { kept.append(current) }
        // A needle can hold a full stop itself ("I owe Dr. Lee money"): compare across the whole text first.
        let left = kept.filter { s in !wanted.contains { contains(s, $0) } }
        var result = left.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        // Sentence splitting can cut a needle in two; if a copy survived, drop the whole text rather than keep it.
        if wanted.contains(where: { contains(result, $0) }) { result = "" }
        return result
    }
}
