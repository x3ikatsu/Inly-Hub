// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One memory: facts with source, confidence, salience and expiry. The nightly tidy keeps it small and current.
// Anything the tidy removes goes to a reversible backup first. Person-initiated deletions are final.

import Foundation

public struct CoreTidyReport: Codable, Equatable, Sendable {
    public var at: Date
    public var scanned: Int
    public var expired: Int
    public var merged: Int
    public var faded: Int
    public var kept: Int
    public var line: String {
        let removed = expired + merged + faded
        if removed == 0 { return "Checked \(scanned) things Inly SI knows. Nothing needed changing." }
        return "Checked \(scanned). Removed \(expired) past their date, merged \(merged), let \(faded) fade. Kept \(kept)."
    }
}

struct TidyBackup: Codable, Sendable {
    var at: Date
    var reason: String
    var fact: CoreFact
}

final class MemoryStore: @unchecked Sendable {
    static let maxFacts = 2_000
    static let maxBackup = 500
    /// Salience halves every 30 days unless the person confirmed the fact.
    static let halfLifeDays = 30.0
    static let fadeBelow = 0.05

    private let storage: CoreStorage
    private var cache: [CoreFact]?

    init(storage: CoreStorage) { self.storage = storage }

    var facts: [CoreFact] {
        if let cache { return cache }
        let list = storage.read(storage.factsURL).flatMap { try? CoreJSON.decoder.decode([CoreFact].self, from: $0) } ?? []
        cache = list
        return list
    }

    static func key(feature: CoreFeature, domain: CoreDomain, text: String) -> String {
        "\(domain.rawValue):\(CoreText.normalize(text))"
    }

    /// Insert, or reinforce the same fact (same domain + same normalized text): confidence rises, never falls here.
    @discardableResult
    func upsert(_ f: CoreFact) throws -> CoreFact {
        var list = facts
        if let i = list.firstIndex(where: { $0.key == f.key }) {
            var cur = list[i]
            cur.confidence = min(1, max(cur.confidence, f.confidence) + (cur.source.feature == f.source.feature ? 0 : 0.05))
            cur.salience = max(cur.salience, f.salience)
            cur.confirmedAt = max(cur.confirmedAt, f.confirmedAt)
            cur.userConfirmed = cur.userConfirmed || f.userConfirmed
            cur.expiresAt = f.expiresAt ?? cur.expiresAt
            cur.sensitivity = max(cur.sensitivity, f.sensitivity)
            cur.stamp = f.stamp
            if cur.source.ref == nil { cur.source = f.source }
            list[i] = cur
            try save(list)
            return cur
        }
        list.append(f)
        if list.count > Self.maxFacts {
            list.sort { ($0.userConfirmed ? 1 : 0, $0.salience) > ($1.userConfirmed ? 1 : 0, $1.salience) }
            list = Array(list.prefix(Self.maxFacts))
        }
        try save(list)
        return f
    }

    func remove(where drop: (CoreFact) -> Bool) throws -> Int {
        let all = facts
        let kept = all.filter { !drop($0) }
        if kept.count != all.count { try save(kept) }
        return all.count - kept.count
    }

    func eraseAll() {
        storage.remove(storage.factsURL)
        storage.remove(storage.tidyBackupURL)
        cache = []
    }

    static func decayed(_ f: CoreFact, now: Date) -> Double {
        if f.userConfirmed { return f.salience }
        let days = max(0, now.timeIntervalSince(f.confirmedAt) / 86_400)
        return f.salience * pow(0.5, days / halfLifeDays)
    }

    /// Plan without writing: what the nightly tidy would do.
    static func plan(_ list: [CoreFact], now: Date) -> (keep: [CoreFact], removed: [(CoreFact, String)]) {
        var removed: [(CoreFact, String)] = []
        var keep: [CoreFact] = []
        for f in list {
            if let e = f.expiresAt, e <= now { removed.append((f, "expired")); continue }
            var g = f
            g.salience = decayed(f, now: now)
            if !g.userConfirmed, g.salience < fadeBelow { removed.append((f, "faded")); continue }
            keep.append(g)
        }
        // Merge near-duplicates in the same domain (word overlap >= 0.8): keep the newer, carry the higher confidence.
        var merged: [CoreFact] = []
        for f in keep.sorted(by: { $0.confirmedAt > $1.confirmedAt }) {
            let w = CoreText.words(f.text)
            if let j = merged.firstIndex(where: { $0.domain == f.domain && jaccard(CoreText.words($0.text), w) >= 0.8 }) {
                merged[j].confidence = max(merged[j].confidence, f.confidence)
                merged[j].userConfirmed = merged[j].userConfirmed || f.userConfirmed
                removed.append((f, "merged"))
            } else {
                merged.append(f)
            }
        }
        return (merged, removed)
    }

    func tidy(now: Date) throws -> CoreTidyReport {
        let all = facts
        let p = Self.plan(all, now: now)
        if !p.removed.isEmpty {
            var backup = storage.read(storage.tidyBackupURL).flatMap { try? CoreJSON.decoder.decode([TidyBackup].self, from: $0) } ?? []
            backup += p.removed.map { TidyBackup(at: now, reason: $0.1, fact: $0.0) }
            if backup.count > Self.maxBackup { backup = Array(backup.suffix(Self.maxBackup)) }
            try storage.writeAtomic(try CoreJSON.encoder.encode(backup), to: storage.tidyBackupURL)
        }
        try save(p.keep)
        return CoreTidyReport(at: now, scanned: all.count,
                              expired: p.removed.filter { $0.1 == "expired" }.count,
                              merged: p.removed.filter { $0.1 == "merged" }.count,
                              faded: p.removed.filter { $0.1 == "faded" }.count,
                              kept: p.keep.count)
    }

    /// Puts back everything the last tidy removed (the backup only holds tidy removals, never the person's deletions).
    func restoreLastTidy() throws -> Int {
        guard let data = storage.read(storage.tidyBackupURL),
              let backup = try? CoreJSON.decoder.decode([TidyBackup].self, from: data),
              let last = backup.map(\.at).max() else { return 0 }
        let back = backup.filter { $0.at == last }.map(\.fact)
        var list = facts
        let have = Set(list.map(\.key))
        let add = back.filter { !have.contains($0.key) }
        list += add
        try save(list)
        try storage.writeAtomic(try CoreJSON.encoder.encode(backup.filter { $0.at != last }), to: storage.tidyBackupURL)
        return add.count
    }

    private func save(_ list: [CoreFact]) throws {
        try storage.writeAtomic(try CoreJSON.encoder.encode(list), to: storage.factsURL)
        cache = list
    }

    static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty && b.isEmpty { return 1 }
        let u = a.union(b).count
        return u == 0 ? 0 : Double(a.intersection(b).count) / Double(u)
    }
}
