// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Future Self journal kind, opt-in local bedtime reminder, morning follow-up. On-device only.

import Foundation
import SwiftData
import UserNotifications

enum JournalKind: String, Codable, Sendable {
    case entry
    case futureSelf
}

enum FutureSelfStore {
    static func latest(in context: ModelContext) -> JournalEntry? {
        all(in: context).first
    }

    static func all(in context: ModelContext) -> [JournalEntry] {
        let rows = (try? context.fetch(FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        return rows.filter { $0.kind == .futureSelf }
    }

    static func save(becoming: String, step: String, in context: ModelContext, now: Date = .now) -> JournalEntry {
        let cal = Calendar.current
        let tomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now) ?? now)
        let entry = JournalEntry(
            text: becoming.trimmingCharacters(in: .whitespacesAndNewlines),
            source: .manual,
            kind: .futureSelf,
            step: step.trimmingCharacters(in: .whitespacesAndNewlines),
            stepFor: tomorrow
        )
        context.insert(entry)
        try? context.save()
        return entry
    }

    static func markStep(of entry: JournalEntry, taken: Bool, in context: ModelContext) {
        entry.stepAnswered = true
        entry.stepTaken = taken
        try? context.save()
    }

    /// A saved step whose morning has arrived and has not been answered yet.
    static func pendingFollowUp(in context: ModelContext, now: Date = .now) -> JournalEntry? {
        let start = Calendar.current.startOfDay(for: now)
        return all(in: context).first { entry in
            guard let when = entry.stepFor, entry.stepAnswered != true else { return false }
            let step = (entry.step ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !step.isEmpty && when <= start.addingTimeInterval(24 * 60 * 60) && when <= now
        }
    }
}

enum FutureSelfReminder {
    static let enabledKey = InlySettingsKey.futureSelfReminder.rawValue
    static let hourKey = InlySettingsKey.futureSelfReminderHour.rawValue
    static let minuteKey = InlySettingsKey.futureSelfReminderMinute.rawValue
    static let ident = "com.inly.hub.winddown"
    static let morningShownKey = InlySettingsKey.futureSelfMorningDay.rawValue

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            Task { await apply() }
        }
    }

    static var hour: Int {
        get {
            let value = UserDefaults.standard.object(forKey: hourKey) as? Int
            return value ?? 22
        }
        set { UserDefaults.standard.set(newValue, forKey: hourKey) }
    }

    static var minute: Int {
        get { UserDefaults.standard.object(forKey: minuteKey) as? Int ?? 0 }
        set { UserDefaults.standard.set(newValue, forKey: minuteKey) }
    }

    static func apply() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [ident])
        guard isEnabled else { return }
        #if DEBUG
        // Simulator screenshots only (-inlyNoNotifPrompt YES): never raise the system permission prompt over a capture.
        if UserDefaults.standard.bool(forKey: "inlyNoNotifPrompt") { return }
        #endif
        let granted: Bool = await withCheckedContinuation { cont in
            center.requestAuthorization(options: [.alert, .sound]) { @Sendable ok, _ in
                cont.resume(returning: ok)
            }
        }
        guard granted else {
            UserDefaults.standard.set(false, forKey: enabledKey)
            return
        }
        var date = DateComponents()
        date.hour = hour
        date.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
        let content = UNMutableNotificationContent()
        content.title = "Wind down"
        content.body = "Your Future Self is ready, if you want it."
        #if !INLY_ADMIN
        InlyComsecNotifications.harden(content)
        #endif
        content.sound = .default
        let request = UNNotificationRequest(identifier: ident, content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func alreadyShowedMorning(now: Date = .now) -> Bool {
        let day = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        return UserDefaults.standard.double(forKey: morningShownKey) == day
    }

    static func markMorningShown(now: Date = .now) {
        UserDefaults.standard.set(Calendar.current.startOfDay(for: now).timeIntervalSince1970, forKey: morningShownKey)
    }
}
