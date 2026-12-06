// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device log of Calm and Bloodbook sessions. Never stores journal or chat text.

import Foundation
import SwiftData

enum InlySessionLog {
    private static let cap = 2000

    static func append(kind: InlySessionKind, start: Date, duration: TimeInterval, engine: String? = nil) {
        guard duration >= 4 else { return }
        var items = load()
        let size: Double
        switch kind {
        case .calm, .bloodbook: size = max(1, duration / 60)
        case .chat: size = 1
        case .journal, .futureSelf: size = 2
        }
        items.append(InlySessionEvent(kind: kind, start: start, duration: duration, size: size, engine: engine))
        if items.count > cap { items.removeFirst(items.count - cap) }
        save(items)
    }

    static func load() -> [InlySessionEvent] {
        guard let data = InlySealedStore.read(.sessions),
              let items = try? JSONDecoder().decode([InlySessionEvent].self, from: data)
        else { return [] }
        return items
    }

    static func save(_ items: [InlySessionEvent]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        InlySealedStore.write(.sessions, data: data)
    }

    static func clear() {
        InlySealedStore.remove(.sessions)
        InlySealedStore.remove(.sessionHides)
        InlyWrappedStore.clear()
        Task { @MainActor in InlyHouseTracker.shared.reset() }
    }

    /// IDs the user removed from Your Sessions on this phone. The underlying chat or journal is not deleted.
    static func hiddenIDs() -> Set<UUID> {
        guard let data = InlySealedStore.read(.sessionHides),
              let ids = try? JSONDecoder().decode([UUID].self, from: data) else { return [] }
        return Set(ids)
    }

    static func hide(_ id: UUID) {
        var ids = hiddenIDs()
        ids.insert(id)
        if let data = try? JSONEncoder().encode(Array(ids)) {
            InlySealedStore.write(.sessionHides, data: data)
        }
    }

    static func unhide(_ id: UUID) {
        var ids = hiddenIDs()
        ids.remove(id)
        if ids.isEmpty {
            InlySealedStore.remove(.sessionHides)
        } else if let data = try? JSONEncoder().encode(Array(ids)) {
            InlySealedStore.write(.sessionHides, data: data)
        }
    }

    /// Build the on-screen set from local SwiftData plus the sealed calm/Bloodbook log.
    /// Simulator-only in-memory demo is used when there is nothing to show, and is never written.
    static func collect(in context: ModelContext, now: Date = Date(), allowDemo: Bool = true) -> [InlySessionEvent] {
        var events: [InlySessionEvent] = load()
        let chats = (try? context.fetch(FetchDescriptor<ChatSession>())) ?? []
        let messages = (try? context.fetch(FetchDescriptor<ChatMessage>())) ?? []
        let counts = Dictionary(grouping: messages) { $0.sessionID }
        for chat in chats {
            let n = counts[chat.id]?.filter { $0.role == .me && !$0.notice }.count ?? 0
            let span = max(60, chat.lastAt.timeIntervalSince(chat.startedAt))
            events.append(InlySessionEvent(
                id: chat.id,
                kind: .chat,
                start: chat.startedAt,
                duration: span,
                size: Double(max(1, n)),
                engine: nil
            ))
        }
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        for entry in entries {
            events.append(InlySessionEvent(
                id: entry.id,
                kind: entry.kind == .futureSelf ? .futureSelf : .journal,
                start: entry.date,
                duration: 120,
                size: 2
            ))
        }
        let hidden = hiddenIDs()
        events.removeAll { hidden.contains($0.id) }
        events.sort { $0.start < $1.start }
        #if targetEnvironment(simulator)
        if allowDemo, events.isEmpty {
            return demo(now: now)
        }
        #endif
        return events
    }

    #if targetEnvironment(simulator)
    /// In-memory only. Never written to disk or to a physical iPhone.
    static func demo(now: Date) -> [InlySessionEvent] {
        let cal = Calendar(identifier: .gregorian)
        var events: [InlySessionEvent] = []
        func at(_ monthsAgo: Int, _ day: Int, _ hour: Int) -> Date {
            let base = cal.date(byAdding: .month, value: -monthsAgo, to: now) ?? now
            var c = cal.dateComponents([.year, .month], from: base)
            c.day = min(28, day)
            c.hour = hour
            return cal.date(from: c) ?? now
        }
        events.append(InlySessionEvent(kind: .chat, start: at(3, 4, 9), duration: 700, size: 9, engine: "Basic"))
        events.append(InlySessionEvent(kind: .calm, start: at(3, 4, 21), duration: 18 * 60, size: 18))
        events.append(InlySessionEvent(kind: .journal, start: at(3, 8, 22), duration: 180, size: 2))
        events.append(InlySessionEvent(kind: .futureSelf, start: at(2, 2, 22), duration: 150, size: 2))
        events.append(InlySessionEvent(kind: .bloodbook, start: at(2, 6, 20), duration: 14 * 60, size: 14))
        for d in [7, 8, 9, 10, 12, 14, 18] {
            events.append(InlySessionEvent(kind: .chat, start: at(1, d, 8 + (d % 3)), duration: 300, size: Double(3 + d % 8), engine: d == 10 ? "Inly SI" : "Basic"))
        }
        events.append(InlySessionEvent(kind: .calm, start: at(1, 14, 21), duration: 10 * 60, size: 10))
        events.append(InlySessionEvent(kind: .bloodbook, start: at(1, 18, 22), duration: 8 * 60, size: 8))
        events.append(InlySessionEvent(kind: .journal, start: at(0, 3, 21), duration: 160, size: 2))
        events.append(InlySessionEvent(kind: .chat, start: at(0, 5, 9), duration: 420, size: 6, engine: "Basic"))
        events.append(InlySessionEvent(kind: .calm, start: at(0, 5, 22), duration: 7 * 60, size: 7))
        return events.sorted { $0.start < $1.start }
    }
    #endif
}
