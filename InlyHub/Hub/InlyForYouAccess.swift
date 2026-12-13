// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Gathers allowed on-device context for For you. Calendar and reminders are read only
// after the person turns each one on. Nothing here is sent off this iPhone.

#if !INLY_EVAL
import EventKit
import Foundation
import SwiftData

enum ForYouAccess {
    private static let store = EKEventStore()

    static var calendarStatus: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    static var remindersStatus: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .reminder) }

    static var calendarAllowed: Bool {
        ForYouPrefs.calendarOn && calendarStatus == .fullAccess
    }

    static var remindersAllowed: Bool {
        ForYouPrefs.remindersOn && remindersStatus == .fullAccess
    }

    static var calendarStatusLine: String {
        switch calendarStatus {
        case .fullAccess: return ForYouPrefs.calendarOn ? "On" : "Off"
        case .denied, .restricted: return String(localized: "Off in iPhone Settings")
        case .writeOnly: return String(localized: "Needs full access in iPhone Settings")
        default: return String(localized: "Off")
        }
    }

    static var remindersStatusLine: String {
        switch remindersStatus {
        case .fullAccess: return ForYouPrefs.remindersOn ? "On" : "Off"
        case .denied, .restricted: return String(localized: "Off in iPhone Settings")
        default: return String(localized: "Off")
        }
    }

    /// Asks iOS for calendar access only when the person turns the switch on.
    @discardableResult
    static func requestCalendar() async -> Bool {
        if calendarStatus == .fullAccess { return true }
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
    }

    @discardableResult
    static func requestReminders() async -> Bool {
        if remindersStatus == .fullAccess { return true }
        do {
            return try await store.requestFullAccessToReminders()
        } catch {
            return false
        }
    }

    static func context(in model: ModelContext?, now: Date = .now, calendar: Calendar = .current) -> ForYouContext {
        var ctx = ForYouContext()
        ctx.places = places()
        ctx.chats = chats(in: model, now: now)
        ctx.calendarAllowed = calendarAllowed
        ctx.remindersAllowed = remindersAllowed
        if ctx.calendarAllowed { ctx.events = events(now: now, calendar: calendar) }
        if ctx.remindersAllowed { ctx.reminders = reminders(now: now) }
        return ctx
    }

    static func cards(in model: ModelContext?, now: Date = .now, calendar: Calendar = .current) -> [ForYouCard] {
        #if DEBUG
        if let seed = debugContext(now: now, calendar: calendar) {
            return ForYouEngine.cards(from: seed, now: now, calendar: calendar, memory: ForYouPrefs.loadMemory())
        }
        #endif
        guard ForYouPrefs.sectionOn else { return [] }
        return ForYouEngine.cards(from: context(in: model, now: now, calendar: calendar), now: now, calendar: calendar, memory: ForYouPrefs.loadMemory())
    }

    private static func places() -> [ForYouPlace] {
        var out: [String: ForYouPlace] = [:]
        for p in SavedPlaces.all() {
            let key = CompanionTravel.key(p.name)
            guard !key.isEmpty else { continue }
            out[key] = ForYouPlace(name: p.name, minutes: nil, mode: nil)
        }
        let mem = RouteMemoryStore.load()
        for (key, stat) in mem.routes {
            if var existing = out[key] {
                existing.minutes = stat.minutes
                existing.mode = stat.mode
                out[key] = existing
            } else {
                out[key] = ForYouPlace(name: key, minutes: stat.minutes, mode: stat.mode)
            }
        }
        return out.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func chats(in model: ModelContext?, now: Date) -> [ForYouChat] {
        guard let model else { return [] }
        let start = now.addingTimeInterval(-7 * 24 * 3600)
        var descriptor = FetchDescriptor<ChatSession>(
            predicate: #Predicate { $0.lastAt >= start },
            sortBy: [SortDescriptor(\.lastAt, order: .reverse)]
        )
        descriptor.fetchLimit = 8
        let sessions = (try? model.fetch(descriptor)) ?? []
        var out: [ForYouChat] = []
        for session in sessions {
            let sid = session.id
            var messages = FetchDescriptor<ChatMessage>(
                predicate: #Predicate { $0.sessionID == sid && $0.notice == false },
                sortBy: [SortDescriptor(\.date, order: .reverse)]
            )
            messages.fetchLimit = 6
            let rows = (try? model.fetch(messages)) ?? []
            let user = rows.first { $0.role == .me }?.text ?? session.title
            guard ForYouEngine.isSafeText(session.title), ForYouEngine.isSafeText(user) else { continue }
            out.append(ForYouChat(sessionID: session.id, title: session.title, userText: user, lastAt: session.lastAt))
        }
        return out
    }

    private static func events(now: Date, calendar: Calendar) -> [ForYouEvent] {
        let start = now.addingTimeInterval(-15 * 60)
        let end = calendar.date(byAdding: .hour, value: 18, to: now) ?? now.addingTimeInterval(18 * 3600)
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred).prefix(8).compactMap { ev in
            let title = ev.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty, ForYouEngine.isSafeText(title) else { return nil }
            return ForYouEvent(id: ev.eventIdentifier ?? ev.calendarItemIdentifier, title: title, start: ev.startDate, isAllDay: ev.isAllDay)
        }
    }

    #if !INLY_ADMIN
    /// 271059: the last reminder snapshot. Home used to wait up to 0.6 s on the main thread for EventKit every time it
    /// appeared (part of the black Home). Now Home uses the last snapshot and EventKit refreshes it in the background.
    nonisolated(unsafe) private static var reminderSnapshot: [ForYouReminder] = []
    nonisolated(unsafe) private static var reminderFetching = false
    private static func reminders(now: Date) -> [ForYouReminder] {
        if !reminderFetching {
            reminderFetching = true
            let pred = store.predicateForIncompleteReminders(withDueDateStarting: now.addingTimeInterval(-7 * 24 * 3600), ending: now.addingTimeInterval(18 * 3600), calendars: nil)
            store.fetchReminders(matching: pred) { list in
                let fresh: [ForYouReminder] = (list ?? []).prefix(8).compactMap { rem in
                    let title = rem.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    guard !title.isEmpty, ForYouEngine.isSafeText(title) else { return nil }
                    return ForYouReminder(id: rem.calendarItemIdentifier, title: title, due: rem.dueDateComponents?.date)
                }
                DispatchQueue.main.async { reminderSnapshot = fresh; reminderFetching = false }
            }
        }
        return reminderSnapshot
    }
    #else
    private static func reminders(now: Date) -> [ForYouReminder] {
        // EventKit's reminder fetch is completion-based; a short snapshot is enough for Home.
        var result: [ForYouReminder] = []
        let group = DispatchGroup()
        group.enter()
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: now.addingTimeInterval(-7 * 24 * 3600), ending: now.addingTimeInterval(18 * 3600), calendars: nil)
        store.fetchReminders(matching: pred) { list in
            result = (list ?? []).prefix(8).compactMap { rem in
                let title = rem.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !title.isEmpty, ForYouEngine.isSafeText(title) else { return nil }
                return ForYouReminder(id: rem.calendarItemIdentifier, title: title, due: rem.dueDateComponents?.date)
            }
            group.leave()
        }
        _ = group.wait(timeout: .now() + 0.6)
        return result
    }
    #endif

    #if DEBUG
    /// UI-test seed. Simulator only, never written as a real event or chat.
    static func debugContext(now: Date, calendar: Calendar) -> ForYouContext? {
        let d = UserDefaults.standard
        guard d.string(forKey: InlySettingsKey.forYouSeed.rawValue) != nil else { return nil }
        if d.bool(forKey: InlySettingsKey.forYouReset.rawValue) { ForYouPrefs.saveMemory(ForYouMemory()) }
        let work = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
        var ctx = ForYouContext()
        ctx.places = [ForYouPlace(name: "work", minutes: 20, mode: .walking)]
        // A recent leave-by ask makes the leave card show at any hour.
        ctx.chats = [
            ForYouChat(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(), title: "I have work at 9, when should I leave?", userText: "I have work at 9, when should I leave?", lastAt: now.addingTimeInterval(-30 * 60)),
            ForYouChat(sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID(), title: "Help me plan the evening", userText: "Help me plan the evening", lastAt: now.addingTimeInterval(-2 * 3600))
        ]
        ctx.calendarAllowed = d.bool(forKey: InlySettingsKey.forYouSeedCalendar.rawValue)
        ctx.remindersAllowed = d.bool(forKey: InlySettingsKey.forYouSeedReminders.rawValue)
        if ctx.calendarAllowed {
            let soon = now.addingTimeInterval(90 * 60)
            ctx.events = [ForYouEvent(id: "seed-cal", title: "Standup", start: soon, isAllDay: false)]
        }
        if ctx.remindersAllowed {
            ctx.reminders = [ForYouReminder(id: "seed-rem", title: "Bring the charger", due: now.addingTimeInterval(2 * 3600))]
        }
        return ctx
    }
    #endif
}
#endif
