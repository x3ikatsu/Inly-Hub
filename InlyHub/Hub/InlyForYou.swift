// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// For you: one to three Home cards from allowed on-device context. Rule-based, works in Basic
// mode, learns from dismissals on this iPhone. Never sends the person's words off the phone.

import Foundation

enum ForYouKind: String, Codable, CaseIterable, Sendable {
    case calendar, reminder, leave, chat
}

enum ForYouAction: Equatable, Sendable {
    case calendar(id: String, start: Date)
    case reminder(String)
    case openChat(UUID)
    case openCompanion
}

struct ForYouCard: Equatable, Identifiable, Sendable {
    var id: String
    var kind: ForYouKind
    var title: String
    var reason: String
    var action: ForYouAction
}

/// A calendar event already allowed on this iPhone.
struct ForYouEvent: Equatable, Sendable {
    var id: String
    var title: String
    var start: Date
    var isAllDay: Bool
}

/// A reminder already allowed on this iPhone.
struct ForYouReminder: Equatable, Sendable {
    var id: String
    var title: String
    var due: Date?
}

/// A saved place or usual trip, already on this iPhone.
struct ForYouPlace: Equatable, Sendable {
    var name: String
    var minutes: Int?
    var mode: TravelMode?
}

/// A recent Inly SI chat, already on this iPhone. `userText` is used only to decide
/// whether the card is safe to show; it is never placed on the card.
struct ForYouChat: Equatable, Sendable {
    var sessionID: UUID
    var title: String
    var userText: String
    var lastAt: Date
}

struct ForYouContext: Equatable, Sendable {
    var places: [ForYouPlace] = []
    var chats: [ForYouChat] = []
    var events: [ForYouEvent] = []
    var reminders: [ForYouReminder] = []
    var calendarAllowed: Bool = false
    var remindersAllowed: Bool = false
}

/// Dismissals kept on this iPhone so the same card is shown less often.
struct ForYouMemory: Codable, Equatable, Sendable {
    var dismissedAt: [String: Date] = [:]
    var kindDismissedAt: [String: [Date]] = [:]

    static let hideDays: Double = 7
    static let kindWindowDays: Double = 14
    static let kindLimit = 3

    func isHidden(_ id: String, kind: ForYouKind, now: Date) -> Bool {
        if let at = dismissedAt[id], now.timeIntervalSince(at) < Self.hideDays * 24 * 3600 { return true }
        let cuts = (kindDismissedAt[kind.rawValue] ?? []).filter { now.timeIntervalSince($0) < Self.kindWindowDays * 24 * 3600 }
        return cuts.count >= Self.kindLimit
    }

    mutating func dismiss(_ card: ForYouCard, now: Date = .now) {
        dismissedAt[card.id] = now
        var list = kindDismissedAt[card.kind.rawValue] ?? []
        list.append(now)
        kindDismissedAt[card.kind.rawValue] = list
    }

    mutating func prune(now: Date = .now) {
        let hide = Self.hideDays * 24 * 3600
        let window = Self.kindWindowDays * 24 * 3600
        dismissedAt = dismissedAt.filter { now.timeIntervalSince($0.value) < hide }
        kindDismissedAt = kindDismissedAt.mapValues { $0.filter { now.timeIntervalSince($0) < window } }.filter { !$0.value.isEmpty }
    }
}

enum ForYouPrefs {
    static let sectionKey = InlySettingsKey.forYouOn.rawValue
    static let calendarKey = InlySettingsKey.forYouCalendar.rawValue
    static let remindersKey = InlySettingsKey.forYouReminders.rawValue
    static let memoryKey = InlySettingsKey.forYouMemory.rawValue

    /// The Home section itself is on by default; calendar and reminders stay off until turned on.
    static var sectionOn: Bool {
        get { UserDefaults.standard.object(forKey: sectionKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: sectionKey) }
    }

    static var calendarOn: Bool {
        get { UserDefaults.standard.bool(forKey: calendarKey) }
        set { UserDefaults.standard.set(newValue, forKey: calendarKey) }
    }

    static var remindersOn: Bool {
        get { UserDefaults.standard.bool(forKey: remindersKey) }
        set { UserDefaults.standard.set(newValue, forKey: remindersKey) }
    }

    static func loadMemory() -> ForYouMemory {
        guard let data = UserDefaults.standard.data(forKey: memoryKey),
              let mem = try? JSONDecoder().decode(ForYouMemory.self, from: data) else { return ForYouMemory() }
        return mem
    }

    static func saveMemory(_ mem: ForYouMemory) {
        UserDefaults.standard.set(try? JSONEncoder().encode(mem), forKey: memoryKey)
    }

    static func dismiss(_ card: ForYouCard, now: Date = .now) {
        var mem = loadMemory()
        mem.prune(now: now)
        mem.dismiss(card, now: now)
        saveMemory(mem)
    }

    static func clear() {
        for k in [sectionKey, calendarKey, remindersKey, memoryKey] {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }
}

enum ForYouEngine {
    static let maxCards = 3

    /// Builds 0...3 cards from allowed context. Pure and deterministic for eval.
    static func cards(from ctx: ForYouContext, now: Date, calendar: Calendar = .current, memory: ForYouMemory = ForYouMemory()) -> [ForYouCard] {
        var mem = memory
        mem.prune(now: now)
        var ranked: [(Int, ForYouCard)] = []
        if ctx.calendarAllowed {
            for ev in ctx.events {
                if let card = calendarCard(ev, now: now, calendar: calendar) {
                    ranked.append((urgency(ev.start, now: now), card))
                }
            }
        }
        if ctx.remindersAllowed {
            for rem in ctx.reminders {
                if let card = reminderCard(rem, now: now, calendar: calendar) {
                    let when = rem.due ?? now
                    ranked.append((urgency(when, now: now) + 20, card))
                }
            }
        }
        // hub-si-header-fix: leave and chat cards open the old Inly SI chat, so they are not built while it is hidden.
        for place in ctx.places where ChatPresenter.publicChatEnabled {
            if let card = leaveCard(place, now: now, calendar: calendar, chats: ctx.chats) {
                ranked.append((leaveUrgency(place, now: now, calendar: calendar), card))
            }
        }
        for chat in ctx.chats where ChatPresenter.publicChatEnabled {
            if let card = chatCard(chat, now: now) {
                let age = max(0, Int(now.timeIntervalSince(chat.lastAt) / 60))
                ranked.append((800 + age, card))
            }
        }
        let filtered = ranked
            .map(\.1)
            .filter { !mem.isHidden($0.id, kind: $0.kind, now: now) }
        // Keep order: lower score first, then stable by id. Dedup by id.
        let ordered = ranked.sorted { a, b in
            if a.0 != b.0 { return a.0 < b.0 }
            return a.1.id < b.1.id
        }
        var seen = Set<String>()
        var out: [ForYouCard] = []
        for (_, card) in ordered where filtered.contains(card) {
            if seen.insert(card.id).inserted {
                out.append(card)
            }
            if out.count == maxCards { break }
        }
        return out
    }

    static func isSafeText(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if CrisisDetector.match(text) != nil { return false }
        if CrisisResource.isCrisisMessage(text) { return false }
        if RacismGuard.match(text) != nil { return false }
        return true
    }

    // MARK: - Cards

    private static func calendarCard(_ ev: ForYouEvent, now: Date, calendar: Calendar) -> ForYouCard? {
        let title = cleanedTitle(ev.title)
        guard isSafeText(title) else { return nil }
        guard ev.start >= now.addingTimeInterval(-15 * 60) else { return nil }
        guard ev.start <= now.addingTimeInterval(18 * 3600) else { return nil }
        let when = ev.isAllDay ? "today" : timeString(ev.start, calendar: calendar)
        return ForYouCard(
            id: "cal:\(ev.id)",
            kind: .calendar,
            title: ev.isAllDay ? title : "\(title) at \(when)",
            reason: String(localized: "Because it's on your calendar today."),
            action: .calendar(id: ev.id, start: ev.start)
        )
    }

    private static func reminderCard(_ rem: ForYouReminder, now: Date, calendar: Calendar) -> ForYouCard? {
        let title = cleanedTitle(rem.title)
        guard isSafeText(title) else { return nil }
        if let due = rem.due {
            guard due <= now.addingTimeInterval(18 * 3600) else { return nil }
            let overdue = due < now
            let when = timeString(due, calendar: calendar)
            let reason = overdue
                ? "Because this reminder was due at \(when)."
                : (calendar.isDate(due, inSameDayAs: now)
                   ? "Because this reminder is due today."
                   : "Because this reminder is coming up.")
            return ForYouCard(id: "rem:\(rem.id)", kind: .reminder, title: title, reason: reason, action: .reminder(rem.id))
        }
        return ForYouCard(
            id: "rem:\(rem.id)",
            kind: .reminder,
            title: title,
            reason: String(localized: "Because this reminder is flagged on this iPhone."),
            action: .reminder(rem.id)
        )
    }

    private static func leaveCard(_ place: ForYouPlace, now: Date, calendar: Calendar, chats: [ForYouChat]) -> ForYouCard? {
        let name = displayPlace(place.name)
        guard isSafeText(name) else { return nil }
        let hour = calendar.component(.hour, from: now)
        let weekday = calendar.component(.weekday, from: now)
        let isWeekend = weekday == 1 || weekday == 7
        let recentAsk = chats.compactMap { CompanionTravel.ask($0.userText) }.first { CompanionTravel.key($0.place) == CompanionTravel.key(place.name) }
        let morningWindow = hour >= 6 && hour <= 10 && !isWeekend
        let askedRecently = recentAsk != nil
        guard morningWindow || askedRecently else { return nil }
        var reason = "Because \(name) is saved on this iPhone."
        if let minutes = place.minutes, let mode = place.mode {
            reason = "Because your usual \(mode.noun) to \(name) is about \(minutesLine(minutes))."
        }
        if askedRecently {
            reason = "Because you asked Inly SI when to leave for \(name)."
        }
        return ForYouCard(
            id: "leave:\(CompanionTravel.key(place.name))",
            kind: .leave,
            title: "Leave for \(name)",
            reason: reason,
            action: .openCompanion
        )
    }

    private static func chatCard(_ chat: ForYouChat, now: Date) -> ForYouCard? {
        guard now.timeIntervalSince(chat.lastAt) <= 48 * 3600 else { return nil }
        guard isSafeText(chat.title), isSafeText(chat.userText) else { return nil }
        // Travel questions already produce a leave card; don't also pin the raw chat.
        if CompanionTravel.ask(chat.userText) != nil { return nil }
        if CompanionCalmMap.ask(chat.userText) != nil { return nil }
        let clipped = clippedTitle(chat.title)
        guard !clipped.isEmpty else { return nil }
        let day: String
        if Calendar.current.isDate(chat.lastAt, inSameDayAs: now) {
            day = "today"
        } else {
            day = "yesterday"
        }
        return ForYouCard(
            id: "chat:\(chat.sessionID.uuidString)",
            kind: .chat,
            title: "Continue: \(clipped)",
            reason: "Because you were talking with Inly SI \(day).",
            action: .openChat(chat.sessionID)
        )
    }

    // MARK: - Helpers

    private static func urgency(_ date: Date, now: Date) -> Int {
        let minutes = Int(date.timeIntervalSince(now) / 60)
        return max(0, minutes)
    }

    private static func leaveUrgency(_ place: ForYouPlace, now: Date, calendar: Calendar) -> Int {
        // Morning leave-by sits with near-term events, not below chats.
        let hour = calendar.component(.hour, from: now)
        if let minutes = place.minutes {
            // Assume a 9:00 arrival when we only know the usual trip length.
            let leaveHour = 9 - (minutes + 10) / 60
            return abs((hour * 60 + calendar.component(.minute, from: now)) - (max(leaveHour, 6) * 60)) 
        }
        return 90 + abs(hour - 8) * 20
    }

    static func timeString(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return InlyLanguage.clock(hour: hour, minute: minute) {
            let h = hour % 12 == 0 ? 12 : hour % 12
            let suffix = hour < 12 ? "AM" : "PM"
            if minute == 0 { return "\(h) \(suffix)" }
            return String(format: "%d:%02d \(suffix)", h, minute)
        }
    }

    static func cleanedTitle(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
    }

    static func clippedTitle(_ raw: String) -> String {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 42 { return trimmed }
        return String(trimmed.prefix(41)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    static func displayPlace(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return t }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func minutesLine(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes) minutes", comment: "Plural: needs one/few/many/other in Russian.") }
        let h = minutes / 60
        let m = minutes % 60
        if m == 0 { return h == 1 ? String(localized: "1 hour") : String(localized: "\(h) hours", comment: "Plural: needs one/few/many/other in Russian.") }
        if h == 1 { return String(localized: "1 hour \(m) minutes", comment: "Plural: needs one/few/many/other in Russian.") }
        return String(localized: "\(h) hours \(m) minutes", comment: "Two numbers; each needs its own Russian plural form.")
    }
}
