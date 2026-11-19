// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One append-only, typed event log. Features can only append. The only rewrites are the person's own deletions
// ("forget this", "forget everything from Bloodbook", "erase all") and the size cap, which drops the oldest lines.

import Foundation

final class EventLog: @unchecked Sendable {
    static let cap = 5_000
    static let compactAt = 6_000

    private let storage: CoreStorage
    private var cache: [CoreEvent]?
    private var refs: Set<String> = []

    init(storage: CoreStorage) { self.storage = storage }

    var events: [CoreEvent] {
        if let cache { return cache }
        var out: [CoreEvent] = []
        if let data = storage.read(storage.eventsURL) {
            for line in data.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
                // Unknown or damaged lines are skipped, never fatal.
                if let e = try? CoreJSON.decoder.decode(CoreEvent.self, from: Data(line)) { out.append(e) }
            }
        }
        cache = out
        refs = Set(out.compactMap(\.sourceRef))
        return out
    }

    func contains(ref: String) -> Bool {
        _ = events
        return refs.contains(ref)
    }

    func append(_ e: CoreEvent) throws {
        _ = events
        var line = try CoreJSON.encoder.encode(e)
        line.append(UInt8(ascii: "\n"))
        try storage.append(line: line, to: storage.eventsURL)
        cache?.append(e)
        if let r = e.sourceRef { refs.insert(r) }
        if (cache?.count ?? 0) > Self.compactAt { try rewrite(Array(cache!.suffix(Self.cap))) }
    }

    /// Person-initiated deletion only.
    func remove(where drop: (CoreEvent) -> Bool) throws -> Int {
        let all = events
        let kept = all.filter { !drop($0) }
        let n = all.count - kept.count
        if n > 0 { try rewrite(kept) }
        return n
    }

    func eraseAll() {
        storage.remove(storage.eventsURL)
        cache = []
        refs = []
    }

    private func rewrite(_ list: [CoreEvent]) throws {
        var data = Data()
        for e in list {
            data.append(try CoreJSON.encoder.encode(e))
            data.append(UInt8(ascii: "\n"))
        }
        try storage.writeAtomic(data, to: storage.eventsURL)
        cache = list
        refs = Set(list.compactMap(\.sourceRef))
    }
}
