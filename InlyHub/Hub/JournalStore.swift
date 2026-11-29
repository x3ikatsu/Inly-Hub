import Foundation
import SwiftData

/// Where a journal entry came from: kept from the chat, or written by hand.
enum JournalSource: String, Codable, Sendable {
    case chat, manual
}

@Model
final class JournalEntry {
    @Attribute(.unique) var id: UUID
    var date: Date
    var text: String
    var sourceRaw: String
    /// The chat message this entry was kept from, if any.
    var messageID: UUID?
    /// "entry" or "futureSelf". Optional so existing journal rows still load.
    var kindRaw: String?
    /// For a Future Self entry, the one small step for tomorrow.
    var step: String?
    /// The morning that step is for.
    var stepFor: Date?
    var stepAnswered: Bool?
    var stepTaken: Bool?
    /// Left out of the encrypted iCloud backup when the text came from an Apple Health reading.
    var omitsBackup: Bool = false

    init(id: UUID = UUID(), date: Date = .now, text: String, source: JournalSource, messageID: UUID? = nil, kind: JournalKind = .entry, step: String? = nil, stepFor: Date? = nil) {
        self.id = id
        self.date = date
        self.text = text
        self.sourceRaw = source.rawValue
        self.messageID = messageID
        self.kindRaw = kind.rawValue
        self.step = step
        self.stepFor = stepFor
        self.stepAnswered = nil
        self.stepTaken = nil
    }

    var source: JournalSource { JournalSource(rawValue: sourceRaw) ?? .manual }
    var kind: JournalKind { JournalKind(rawValue: kindRaw ?? "") ?? .entry }
}

enum ChatRole: String, Codable, Sendable {
    case me, inly
}

@Model
final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var date: Date
    var roleRaw: String
    var text: String
    /// Folded into the rolling summary; still shown, no longer sent as a turn.
    var summarized: Bool
    /// A system notice (model unavailable, declined). Never sent to the model.
    var notice: Bool
    var kept: Bool
    /// Left out of the encrypted iCloud backup. Set when this line was written with an Apple Health snapshot.
    var omitsBackup: Bool = false
    /// The chat this message belongs to. Nil only for messages saved before history existed (migrated on launch).
    var sessionID: UUID?

    init(id: UUID = UUID(), date: Date = .now, role: ChatRole, text: String, notice: Bool = false, session: UUID? = nil) {
        self.sessionID = session
        self.id = id
        self.date = date
        self.roleRaw = role.rawValue
        self.text = text
        self.summarized = false
        self.notice = notice
        self.kept = false
    }

    var role: ChatRole { ChatRole(rawValue: roleRaw) ?? .inly }
}

/// One chat in History. Messages point at it by `sessionID`; each chat keeps its own rolling summary.
@Model
final class ChatSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var lastAt: Date
    /// First line of the chat, shown in History.
    var title: String
    /// Rolling summary of this chat's older turns.
    var summary: String

    init(id: UUID = UUID(), startedAt: Date = .now, lastAt: Date? = nil, title: String = "", summary: String = "") {
        self.id = id
        self.startedAt = startedAt
        self.lastAt = lastAt ?? startedAt
        self.title = title
        self.summary = summary
    }

    static func title(from text: String) -> String {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
        return String(line.prefix(80))
    }
}

/// Legacy single rolling summary (before chat sessions). Read once during migration.
@Model
final class CompanionMemory {
    var summary: String
    var updated: Date

    init(summary: String = "", updated: Date = .now) {
        self.summary = summary
        self.updated = updated
    }
}

/// Local, private store. No CloudKit, no server.
enum InlyStore {
    static let schema = Schema([JournalEntry.self, ChatMessage.self, ChatSession.self, CompanionMemory.self, CompanionNote.self, MemoryNote.self, AccessLogEntry.self, SessionLesson.self, BugEvent.self, BugReportEntry.self])

    static let container: ModelContainer = {
        let config = ModelConfiguration("InlyCompanion", schema: schema, cloudKitDatabase: .none)
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            InlyFileProtection.protectStores()
            return container
        }
        // Last resort so the app still opens; nothing is written to disk.
        let memory = ModelConfiguration("InlyCompanionMemory", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try! ModelContainer(for: schema, configurations: [memory])
    }()

    static func legacySummary(in context: ModelContext) -> String {
        (try? context.fetch(FetchDescriptor<CompanionMemory>()).first?.summary) ?? ""
    }

    static func session(_ id: UUID?, in context: ModelContext) -> ChatSession? {
        guard let id else { return nil }
        var d = FetchDescriptor<ChatSession>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    /// Deletes one chat and its messages. Journal entries kept from it stay.
    static func delete(_ session: ChatSession, in context: ModelContext) {
        let sid: UUID? = session.id
        try? context.delete(model: ChatMessage.self, where: #Predicate { $0.sessionID == sid })
        context.delete(session)
        try? context.save()
    }

    /// Erases all Inly Hub data stored on this iPhone. Does not touch Apple Health.
    static func deleteAllUserData(in context: ModelContext) {
        try? context.delete(model: ChatMessage.self)
        try? context.delete(model: ChatSession.self)
        try? context.delete(model: JournalEntry.self)
        try? context.delete(model: CompanionMemory.self)
        try? context.delete(model: CompanionNote.self)
        try? context.delete(model: MemoryNote.self)
        try? context.save()
        InlySessionLog.clear()
    }

    /// Clears app-local preferences. Leaves debug-only skip flags alone.
    static func clearLocalPreferences() {
        let d = UserDefaults.standard
        d.removeObject(forKey: "inlyLearningPaused")
        d.removeObject(forKey: "inlyCurrentSession")
        d.removeObject(forKey: "inlyLearnedThrough")
        d.removeObject(forKey: "inly-bb-rsi")
        d.removeObject(forKey: "inly-bb-seasons")
        d.removeObject(forKey: "inly-bb-kinds")
        d.removeObject(forKey: "inly-hand-bb")
        d.removeObject(forKey: "inly.recentPoems")
        d.removeObject(forKey: "inly.pendingStartCalm")
        InlyProtectedPrefs.clearSessionPreferences()
        InlySessionLog.clear()
        d.removeObject(forKey: WalkNudge.dayKey)
        d.removeObject(forKey: FutureSelfReminder.enabledKey)
        d.removeObject(forKey: FutureSelfReminder.hourKey)
        d.removeObject(forKey: FutureSelfReminder.minuteKey)
        d.removeObject(forKey: FutureSelfReminder.morningShownKey)
        // Apple Maps travel times: back to off, saved places and learned trips gone.
        d.removeObject(forKey: InlyMapsPrefs.optInKey)
        d.removeObject(forKey: SavedPlaces.key)
        d.removeObject(forKey: RouteMemoryStore.key)
        d.removeObject(forKey: CalmMapMemory.key)
        ForYouPrefs.clear()
        InlyVoicePrefs.clear()
        d.removeObject(forKey: CalmAudioPrefs.voiceOnKey)
        d.removeObject(forKey: CalmAudioPrefs.voiceVolumeKey)
        d.removeObject(forKey: CalmAudioPrefs.weatherOnKey)
        d.removeObject(forKey: CalmAudioPrefs.weatherVolumeKey)
        d.removeObject(forKey: CalmAudioPrefs.silenceKey)
        Task { await FutureSelfReminder.apply() }
    }
}

enum JournalDate {
    static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yy"
        return f
    }()

    static func string(_ date: Date) -> String { short.string(from: date) }
}

#if DEBUG
#if !INLY_ADMIN
enum JournalSeed {
    /// Mirrors the approved web mockup so screenshots have something to show.
    static func seedIfEmpty(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<JournalEntry>())) ?? 0
        guard count == 0 else { return }
        let cal = Calendar(identifier: .gregorian)
        func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 21)) ?? .now }
        context.insert(JournalEntry(date: day(8), text: "BLOODBOOK should feel like a slow-down, not a stage.", source: .manual))
        context.insert(JournalEntry(date: day(12), text: "Notes on the parent house and the two names I want to keep close.", source: .manual))
        context.insert(JournalEntry(date: day(14), text: "Can this stay between us?", source: .chat))
        try? context.save()
    }
}

enum HistorySeed {
    /// Two earlier chats so History has days to group. Canned lines, not model output.
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<ChatSession>())) ?? 0
        guard count < 2 else { return }
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now))!.addingTimeInterval(23 * 3600 + 10 * 60)
        let earlier = cal.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 8, minute: 40)) ?? .now
        add([("me", "Couldn't sleep again. The house felt too loud."),
             ("inly", "Loud with noise, or loud with thoughts?"),
             ("me", "Thoughts. Mostly about the names."),
             ("inly", "Let them be loud for a minute. Which one keeps coming back?")], at: yesterday, in: context)
        add([("me", "Morning. I want to start BLOODBOOK slower."),
             ("inly", "Slower sounds right. What would the first quiet page hold?")], at: earlier, in: context)
        try? context.save()
    }

    private static func add(_ turns: [(String, String)], at start: Date, in context: ModelContext) {
        let s = ChatSession(startedAt: start, title: ChatSession.title(from: turns[0].1))
        context.insert(s)
        for (i, t) in turns.enumerated() {
            let date = start.addingTimeInterval(Double(i) * 50)
            context.insert(ChatMessage(date: date, role: t.0 == "me" ? .me : .inly, text: t.1, session: s.id))
            s.lastAt = date
        }
    }
}
#endif
#endif
