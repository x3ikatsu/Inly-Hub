// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Weekly Bloodbook check-in: one Monday offer, timed on this iPhone, shown as a Live Activity.
// Inly's mission is to give people their time back, so this is weekly, short, and never mid-week nagging.
// Local ActivityKit and a local notification only. No push. User-facing strings follow the existing copy rule (no banned adjective).

import ActivityKit
import EventKit
import Foundation
import SwiftUI
import UserNotifications

enum WeeklyCheckInCopy {
    static let title = "Bloodbook"
    static let notificationTitle = "Inly"
    static let headline = String(localized: "This week's check-in")
    static let invitation = String(localized: "A short check-in for this week. Take a minute when you're ready.")
    static let respect = String(localized: "This is meant to be short. Your time is yours.")
    static let lockDetail = String(localized: "Your time is yours.")
    static let notificationBody = String(localized: "A short check-in for this week, when you have a minute.")
    static let prompt = String(localized: "How are you, in a line or two.")
    static let done = String(localized: "Done")
    static let notThisWeek = String(localized: "Not this week")
    static let openBloodbook = String(localized: "Open Bloodbook")
    static let historyTitle = String(localized: "Earlier check-ins")
    static let emptyHistory = String(localized: "No earlier check-ins yet. When you finish one, it will be here.")
    static let offLine = String(localized: "Weekly Bloodbook check-ins are off. You can turn them on again below.")
    static let all: [String] = [title, notificationTitle, headline, invitation, respect, lockDetail, notificationBody, prompt, done, notThisWeek, openBloodbook, historyTitle, emptyHistory, offLine]
}

struct WeeklyCheckInRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var monday: Date
    var scheduledAt: Date
    var source: String
    var offeredAt: Date?
    var openedAt: Date?
    var completedAt: Date?
    var dismissedAt: Date?
    var note: String

    var statusLine: String {
        if completedAt != nil { return String(localized: "Done") }
        if dismissedAt != nil { return String(localized: "Set aside") }
        if openedAt != nil { return String(localized: "Opened") }
        if offeredAt != nil { return String(localized: "Offered") }
        return String(localized: "Planned")
    }
}

@MainActor
@Observable
final class WeeklyCheckInStore {
    static let shared = WeeklyCheckInStore()
    static let enabledKey = InlySettingsKey.weeklyBloodbookCheckInEnabled.rawValue
    static let unlocksKey = InlySettingsKey.weeklyBloodbookCheckInUnlocksV1.rawValue
    static let freeKey = InlySettingsKey.weeklyBloodbookCheckInFreeV1.rawValue
    static let recordsKey = InlySettingsKey.weeklyBloodbookCheckInRecordsV1.rawValue
    static let darkHoursKey = InlySettingsKey.weeklyBloodbookCheckInDarkHoursV1.rawValue
    static let notificationId = "com.inly.hub.weeklyBloodbookCheckIn"
    /// Legacy daily identifiers, cancelled so a daily check-in never fires.
    static let retiredDailyIds = [
        "com.inly.hub.dailyCheckIn",
        "com.inly.hub.checkin.daily",
        "com.inly.hub.daily.bloodbook.checkin"
    ]

    private(set) var records: [WeeklyCheckInRecord] = []
    private(set) var unlocks: [Date] = []
    private(set) var freeStarts: [Date] = []
    private(set) var darkHours: [Int] = []
    var isPresented = false
    var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            if !newValue {
                Task { await WeeklyCheckInScheduler.cancelPending() }
                isPresented = false
            } else {
                Task { await WeeklyCheckInScheduler.reschedule(from: self) }
            }
        }
    }

    init() { load() }

    var history: [WeeklyCheckInRecord] {
        records.sorted { $0.monday > $1.monday }
    }

    func record(for monday: Date, calendar: Calendar = .current) -> WeeklyCheckInRecord? {
        let start = calendar.startOfDay(for: monday)
        return records.first { calendar.startOfDay(for: $0.monday) == start }
    }

    func completedThisWeek(now: Date = .now, calendar: Calendar = .current) -> Bool {
        WeeklyCheckInTiming.alreadyCompletedThisWeek(
            lastCompletedAt: records.compactMap(\.completedAt).max(),
            now: now,
            calendar: calendar
        )
    }

    func noteUnlock(at date: Date = .now) {
        unlocks.append(date)
        if unlocks.count > 400 { unlocks = Array(unlocks.suffix(400)) }
        persistDates()
    }

    func noteFreeStart(at date: Date = .now) {
        freeStarts.append(date)
        if freeStarts.count > 200 { freeStarts = Array(freeStarts.suffix(200)) }
        persistDates()
    }

    func noteDarkHour(_ hour: Int) {
        guard (0...23).contains(hour) else { return }
        if !darkHours.contains(hour) {
            darkHours.append(hour)
            darkHours.sort()
            persistDarkHours()
        }
    }

    @discardableResult
    func upsertPlan(_ plan: WeeklyCheckInPlan, calendar: Calendar = .current) -> WeeklyCheckInRecord {
        let start = calendar.startOfDay(for: plan.monday)
        if let i = records.firstIndex(where: { calendar.startOfDay(for: $0.monday) == start }) {
            records[i].scheduledAt = plan.fireAt
            records[i].source = plan.source
            persistRecords()
            return records[i]
        }
        let rec = WeeklyCheckInRecord(
            id: "bb-week-\(Int(start.timeIntervalSince1970))",
            monday: start,
            scheduledAt: plan.fireAt,
            source: plan.source,
            offeredAt: nil,
            openedAt: nil,
            completedAt: nil,
            dismissedAt: nil,
            note: ""
        )
        records.insert(rec, at: 0)
        if records.count > 52 { records = Array(records.prefix(52)) }
        persistRecords()
        return rec
    }

    func markOffered(monday: Date, at: Date = .now, calendar: Calendar = .current) {
        mutate(monday, calendar: calendar) { rec in
            if rec.offeredAt == nil { rec.offeredAt = at }
        }
    }

    func markOpened(monday: Date, at: Date = .now, calendar: Calendar = .current) {
        mutate(monday, calendar: calendar) { rec in
            if rec.openedAt == nil { rec.openedAt = at }
        }
        isPresented = true
    }

    func markCompleted(monday: Date, note: String, at: Date = .now, calendar: Calendar = .current) {
        mutate(monday, calendar: calendar) { rec in
            rec.completedAt = at
            rec.note = String(note.prefix(280))
        }
        isPresented = false
        Task { await WeeklyCheckInLiveActivity.end() }
        Task { await WeeklyCheckInScheduler.reschedule(from: self) }
    }

    func markDismissed(monday: Date, at: Date = .now, calendar: Calendar = .current) {
        mutate(monday, calendar: calendar) { rec in
            if rec.dismissedAt == nil { rec.dismissedAt = at }
        }
        isPresented = false
        Task { await WeeklyCheckInLiveActivity.end() }
    }

    func present() { isPresented = true }

    /// Drops check-in notes from memory. Does not write them back.
    func discardForErase() {
        records = []
        unlocks = []
        freeStarts = []
        darkHours = []
        isPresented = false
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.enabledKey)
        defaults.removeObject(forKey: Self.recordsKey)
        defaults.removeObject(forKey: Self.unlocksKey)
        defaults.removeObject(forKey: Self.freeKey)
        defaults.removeObject(forKey: Self.darkHoursKey)
    }

    private func mutate(_ monday: Date, calendar: Calendar, _ body: (inout WeeklyCheckInRecord) -> Void) {
        let start = calendar.startOfDay(for: monday)
        if let i = records.firstIndex(where: { calendar.startOfDay(for: $0.monday) == start }) {
            body(&records[i])
        }
        persistRecords()
    }

    // Storage (plan item 8, 18 Nov 2026): the records (with the free-text note), unlock and free times, and dark
    // hours live in the encrypted sealed store through InlyProtectedPrefs, not in UserDefaults (which is backed up
    // in plain form). InlyProtectedPrefs.migrateOnce moves old values across and removes a UserDefaults copy only
    // after the encrypted copy reads back identical. Until the store can be opened (iPhone locked, Keychain not
    // ready) this reads any not-yet-migrated UserDefaults copy and keeps changes in memory; it never writes
    // personal data back to UserDefaults.
    private var vaultLoaded = false

    private func load() {
        let d = UserDefaults.standard
        vaultLoaded = InlyProtectedPrefs.isAvailable
        let recordsData = InlyProtectedPrefs.data(forKey: Self.recordsKey) ?? d.data(forKey: Self.recordsKey)
        if let data = recordsData,
           let list = try? JSONDecoder().decode([WeeklyCheckInRecord].self, from: data) {
            records = list
        }
        unlocks = Self.decodeDates(InlyProtectedPrefs.data(forKey: Self.unlocksKey) ?? d.data(forKey: Self.unlocksKey))
        freeStarts = Self.decodeDates(InlyProtectedPrefs.data(forKey: Self.freeKey) ?? d.data(forKey: Self.freeKey))
        if let data = InlyProtectedPrefs.data(forKey: Self.darkHoursKey), let list = try? JSONDecoder().decode([Int].self, from: data) {
            darkHours = list
        } else {
            darkHours = (d.array(forKey: Self.darkHoursKey) as? [Int]) ?? []
        }
    }

    /// The store opened after a locked launch: fold what's stored together with what changed in memory meanwhile.
    private func catchUpIfNeeded() {
        guard !vaultLoaded, InlyProtectedPrefs.isAvailable else { return }
        let mem = (records, unlocks, freeStarts, darkHours)
        load()
        var byMonday: [Date: WeeklyCheckInRecord] = [:]
        for r in records { byMonday[Calendar.current.startOfDay(for: r.monday)] = r }
        for r in mem.0 { byMonday[Calendar.current.startOfDay(for: r.monday)] = r }   // in-memory changes win
        records = byMonday.values.sorted { $0.monday < $1.monday }
        unlocks = Array(Array(Set(unlocks + mem.1)).sorted().suffix(400))
        freeStarts = Array(Array(Set(freeStarts + mem.2)).sorted().suffix(200))
        darkHours = Array(Set(darkHours + mem.3)).sorted()
        if let data = try? JSONEncoder().encode(records) { InlyProtectedPrefs.setData(data, forKey: Self.recordsKey) }
        persistDatesNow()
        persistDarkHoursNow()
    }

    private func persistRecords() {
        catchUpIfNeeded()
        if let data = try? JSONEncoder().encode(records) {
            InlyProtectedPrefs.setData(data, forKey: Self.recordsKey)
        }
    }

    private func persistDates() {
        catchUpIfNeeded()
        persistDatesNow()
    }

    private func persistDatesNow() {
        #if INLY_ADMIN
        InlyProtectedPrefs.setData(Self.encodeDates(unlocks), forKey: Self.unlocksKey)
        InlyProtectedPrefs.setData(Self.encodeDates(freeStarts), forKey: Self.freeKey)
        #else
        // GB-27: noteUnlock runs during the app's first SwiftUI commit; the encrypted write now happens off the
        // main thread (in order, flushed when the app leaves the foreground). The values are in the shared
        // in-memory bag immediately, so reads in this launch see them.
        InlyProtectedPrefs.setDataDeferred(Self.encodeDates(unlocks), forKey: Self.unlocksKey)
        InlyProtectedPrefs.setDataDeferred(Self.encodeDates(freeStarts), forKey: Self.freeKey)
        #endif
    }

    private func persistDarkHours() {
        catchUpIfNeeded()
        persistDarkHoursNow()
    }

    private func persistDarkHoursNow() {
        if let data = try? JSONEncoder().encode(darkHours) {
            InlyProtectedPrefs.setData(data, forKey: Self.darkHoursKey)
        }
    }

    private static func encodeDates(_ dates: [Date]) -> Data {
        (try? JSONEncoder().encode(dates.map(\.timeIntervalSince1970))) ?? Data()
    }

    private static func decodeDates(_ data: Data?) -> [Date] {
        guard let data, let raw = try? JSONDecoder().decode([TimeInterval].self, from: data) else { return [] }
        return raw.map { Date(timeIntervalSince1970: $0) }
    }
}

enum WeeklyCheckInSignalsFactory {
    static func make(store: WeeklyCheckInStore, now: Date, calendar: Calendar, isDark: Bool?) -> WeeklyCheckInSignals {
        let busy = calendarBusy(on: WeeklyCheckInTiming.monday(for: now, calendar: calendar), calendar: calendar)
        let quiet = WeeklyCheckInQuietHours.learned(from: store.unlocks, calendar: calendar)
        return WeeklyCheckInSignals(
            unlocks: store.unlocks,
            freeStarts: store.freeStarts,
            busy: busy,
            quietMinutes: quiet,
            isDark: isDark,
            darkHours: store.darkHours,
            lastCompletedAt: store.records.compactMap(\.completedAt).max()
        )
    }

    /// Uses calendar only when the person already granted it for For you. Never asks here.
    static func calendarBusy(on monday: Date, calendar: Calendar) -> [WeeklyCheckInBusy] {
        guard ForYouAccess.calendarAllowed else { return [] }
        let start = calendar.startOfDay(for: monday)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let store = EKEventStore()
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred).compactMap { ev in
            guard let s = ev.startDate, let e = ev.endDate else { return nil }
            return WeeklyCheckInBusy(start: s, end: e)
        }
    }
}

enum WeeklyCheckInScheduler {
    static func reschedule(from store: WeeklyCheckInStore, now: Date = .now, calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [WeeklyCheckInStore.notificationId] + WeeklyCheckInStore.retiredDailyIds)
        guard store.isEnabled else { return }
        let isDark = currentDarkSignal(now: now, calendar: calendar, store: store)
        let signals = WeeklyCheckInSignalsFactory.make(store: store, now: now, calendar: calendar, isDark: isDark)
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: calendar, signals: signals)
        let rec = store.upsertPlan(plan, calendar: calendar)
        hookScheduled(plan)
        if WeeklyCheckInTiming.shouldOffer(now: now, plan: plan, completed: rec.completedAt != nil, calendar: calendar) {
            store.markOffered(monday: plan.monday, at: now, calendar: calendar)
            await WeeklyCheckInLiveActivity.start(plan: plan)
            hookOffered(plan)
            return
        }
        // Next fire only (not a repeating daily trigger).
        guard rec.completedAt == nil, rec.dismissedAt == nil else { return }
        #if DEBUG
        // Simulator screenshots only (-inlyNoNotifPrompt YES): never raise the system permission prompt over a capture.
        if UserDefaults.standard.bool(forKey: "inlyNoNotifPrompt") { return }
        #endif
        let granted: Bool = await withCheckedContinuation { cont in
            center.requestAuthorization(options: [.alert, .sound]) { @Sendable ok, _ in
                cont.resume(returning: ok)
            }
        }
        guard granted else { return }
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: plan.fireAt)
        parts.weekday = 2
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        let content = UNMutableNotificationContent()
        // Logos only (Ry's yes, Nov 29 2026): the lock screen says "Inly", never "Bloodbook". WeeklyCheckInCopy.title
        // stays "Bloodbook" for VoiceOver on the check-in sheet's mark.
        content.title = WeeklyCheckInCopy.notificationTitle
        content.body = WeeklyCheckInCopy.notificationBody
        #if !INLY_ADMIN
        InlyComsecNotifications.harden(content)
        #endif
        content.sound = .default
        content.categoryIdentifier = "inly.weeklyBloodbookCheckIn"
        content.threadIdentifier = "inly.weekly-checkin"
        let request = UNNotificationRequest(identifier: WeeklyCheckInStore.notificationId, content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func cancelPending() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [WeeklyCheckInStore.notificationId] + WeeklyCheckInStore.retiredDailyIds)
        await WeeklyCheckInLiveActivity.end()
    }

    static func currentDarkSignal(now: Date, calendar: Calendar, store: WeeklyCheckInStore) -> Bool? {
        #if INLY_ADMIN
        if InlyAdaptiveRed.shared?.output.isDark == true {
            store.noteDarkHour(calendar.component(.hour, from: now))
            return true
        }
        return InlyAdaptiveRed.shared == nil ? nil : false
        #else
        let hour = calendar.component(.hour, from: now)
        if store.darkHours.contains(hour) { return true }
        return nil
        #endif
    }

    private static func hookScheduled(_ plan: WeeklyCheckInPlan) {
        #if INLY_ADMIN
        InlySICoreHooks.weeklyCheckInScheduled(source: plan.source, fireAt: plan.fireAt, usedDefault: plan.usedDefault)
        #endif
    }

    private static func hookOffered(_ plan: WeeklyCheckInPlan) {
        #if INLY_ADMIN
        InlySICoreHooks.weeklyCheckInOffered(source: plan.source)
        #endif
    }
}

enum WeeklyCheckInLiveActivity {
    /// Off the main actor: ActivityKit's update is @concurrent, so the activity is looked up here, not sent across.
    nonisolated private static func updateExisting(_ content: ActivityContent<CalmSessionAttributes.ContentState>) async {
        for activity in Activity<CalmSessionAttributes>.activities where activity.attributes.kind == .weeklyCheckIn {
            await activity.update(content)
            return
        }
    }

    @MainActor
    static func start(plan: WeeklyCheckInPlan) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Do not interrupt an in-progress Calm / Wind down / Bloodbook breath session.
        let existing = Activity<CalmSessionAttributes>.activities
        if existing.contains(where: { $0.attributes.kind != .weeklyCheckIn }) { return }
        let now = Date()
        let state = CalmSessionAttributes.ContentState(
            phase: .inhale,
            phaseStart: now,
            phaseEnd: plan.windowEnd,
            sessionStart: plan.windowStart,
            sessionEnd: plan.windowEnd,
            line: WeeklyCheckInCopy.invitation,
            ambience: WeeklyCheckInCopy.lockDetail,
            minutesLeft: nil,
            speaking: false
        )
        let content = ActivityContent(state: state, staleDate: plan.windowEnd)
        if existing.contains(where: { $0.attributes.kind == .weeklyCheckIn }) {
            await updateExisting(content)
            return
        }
        do {
            _ = try Activity.request(
                attributes: CalmSessionAttributes(kind: .weeklyCheckIn),
                content: content,
                pushType: nil
            )
        } catch {
            #if DEBUG
            print("Inly weekly check-in LA: request failed \(error)")
            #endif
        }
    }

    @MainActor
    static func end() async {
        await CalmSessionActions.end(kinds: [.weeklyCheckIn])
    }

    @MainActor
    static func isActive() -> Bool {
        Activity<CalmSessionAttributes>.activities.contains { $0.attributes.kind == .weeklyCheckIn }
    }
}

enum WeeklyCheckInNotify {
    static let categoryId = "inly.weeklyBloodbookCheckIn"

    @MainActor
    static func installDelegate() {
        if UNUserNotificationCenter.current().delegate == nil {
            UNUserNotificationCenter.current().delegate = WeeklyCheckInNotifyDelegate.shared
        }
    }

    @MainActor
    static func install() {
        let open = UNNotificationAction(identifier: "open", title: "Open", options: [.foreground])
        let later = UNNotificationAction(identifier: "later", title: "Not this week", options: [])
        let category = UNNotificationCategory(identifier: categoryId, actions: [open, later], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
        if UNUserNotificationCenter.current().delegate == nil {
            UNUserNotificationCenter.current().delegate = WeeklyCheckInNotifyDelegate.shared
        }
    }
}

final class WeeklyCheckInNotifyDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = WeeklyCheckInNotifyDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.identifier == WeeklyCheckInStore.notificationId {
            await MainActor.run {
                NotificationCenter.default.post(name: .inlyOpenWeeklyCheckIn, object: "offer")
            }
            return [.banner, .sound, .list]
        }
        return [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == WeeklyCheckInStore.notificationId
                || response.notification.request.content.categoryIdentifier == WeeklyCheckInNotify.categoryId else { return }
        if response.actionIdentifier == "later" || response.actionIdentifier == UNNotificationDismissActionIdentifier {
            await MainActor.run {
                NotificationCenter.default.post(name: .inlyDismissWeeklyCheckIn, object: nil)
            }
            return
        }
        await MainActor.run {
            NotificationCenter.default.post(name: .inlyOpenWeeklyCheckIn, object: "open")
        }
    }
}

struct WeeklyCheckInHost: ViewModifier {
    var model: HubModel
    @State private var store = WeeklyCheckInStore.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $store.isPresented) {
                WeeklyCheckInView(store: store, onOpenBloodbook: { model.openBloodbook() })
                    #if INLY_ADMIN
                    .presentationDetents([.medium, .large])
                    #else
                    // GB-35: at the medium height the last link ("Open Bloodbook") sat cut off at the screen edge.
                    .presentationDetents([.large])
                    #endif
                    .presentationDragIndicator(.visible)
                    .preferredColorScheme(.dark)
            }
            .onAppear {
                #if INLY_ADMIN
                WeeklyCheckInNotify.install()
                store.noteUnlock()
                Task { await handleForeground() }
                #else
                // GB-27 launch: the notification delegate is set at once (a tap on a check-in notification at cold
                // launch still lands), but the category registration, the unlock note and the weekly scheduling run
                // after the first frame instead of inside the first SwiftUI commit.
                WeeklyCheckInNotify.installDelegate()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1200))
                    WeeklyCheckInNotify.install()
                    store.noteUnlock()
                    await handleForeground()
                }
                #endif
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    store.noteUnlock()
                    Task { await handleForeground() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .inlyOpenWeeklyCheckIn)) { note in
                Task { await open(fromOffer: (note.object as? String) == "offer") }
            }
            .onReceive(NotificationCenter.default.publisher(for: .inlyDismissWeeklyCheckIn)) { _ in
                let monday = WeeklyCheckInTiming.monday(for: .now, calendar: .current)
                store.markDismissed(monday: monday)
            }
            .onReceive(NotificationCenter.default.publisher(for: .inlyEndCalmSession)) { _ in
                #if DEBUG
                if WeeklyCheckInLiveActivity.isActive() == false,
                   store.isPresented,
                   UserDefaults.standard.bool(forKey: InlySettingsKey.keepWeeklyCheckIn.rawValue) {
                    // Calm end is handled elsewhere; weekly check-in uses its own dismiss intent.
                }
                #endif
            }
    }

    private func handleForeground() async {
        await WeeklyCheckInScheduler.reschedule(from: store)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: InlySettingsKey.weeklyCheckInNow.rawValue)
            || ["bbcheckin", "weeklycheckin"].contains(UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) ?? "") {
            await open(fromOffer: true)
            return
        }
        #endif
        let calendar = Calendar.current
        let now = Date()
        let isDark = WeeklyCheckInScheduler.currentDarkSignal(now: now, calendar: calendar, store: store)
        let signals = WeeklyCheckInSignalsFactory.make(store: store, now: now, calendar: calendar, isDark: isDark)
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: calendar, signals: signals)
        let rec = store.record(for: plan.monday, calendar: calendar)
        // First offer of the window only. Closing the sheet does not bring it back on the next unlock;
        // the lock-screen activity and the notification still can.
        if WeeklyCheckInTiming.shouldOffer(now: now, plan: plan, completed: rec?.completedAt != nil, calendar: calendar),
           rec?.openedAt == nil, rec?.dismissedAt == nil {
            await open(fromOffer: true)
        }
    }

    private func open(fromOffer: Bool) async {
        let calendar = Calendar.current
        let now = Date()
        let isDark = WeeklyCheckInScheduler.currentDarkSignal(now: now, calendar: calendar, store: store)
        let signals = WeeklyCheckInSignalsFactory.make(store: store, now: now, calendar: calendar, isDark: isDark)
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: calendar, signals: signals)
        store.upsertPlan(plan, calendar: calendar)
        if fromOffer {
            store.markOffered(monday: plan.monday, at: now, calendar: calendar)
            await WeeklyCheckInLiveActivity.start(plan: plan)
        }
        store.markOpened(monday: plan.monday, at: now, calendar: calendar)
        #if INLY_ADMIN
        InlySICoreHooks.weeklyCheckInOpened()
        #endif
        model.openBloodbook()
        store.present()
    }
}

struct WeeklyCheckInView: View {
    @Bindable var store: WeeklyCheckInStore
    var onOpenBloodbook: () -> Void
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss
    #if !INLY_ADMIN
    /// 271074: optional one-tap mood (0 dim ... 4 bright). On this iPhone only; see WeeklyCheckInMood.
    @State private var mood: Int?
    #endif

    private var calendar: Calendar { .current }
    private var monday: Date { WeeklyCheckInTiming.monday(for: .now, calendar: calendar) }
    private var current: WeeklyCheckInRecord? { store.record(for: monday, calendar: calendar) }
    private var past: [WeeklyCheckInRecord] {
        store.history.filter { calendar.startOfDay(for: $0.monday) != calendar.startOfDay(for: monday) && ($0.completedAt != nil || !($0.note.isEmpty)) }
    }

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        calmBody
        #endif
    }

    private var legacyBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(WeeklyCheckInCopy.headline)
                        .font(.inlyText(28, weight: .regular, admin: .system(size: 28, weight: .regular, design: .serif)))
                        .foregroundStyle(HubTheme.fg)
                    Text(WeeklyCheckInCopy.invitation)
                        .font(.inly(17))
                        .foregroundStyle(HubTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(WeeklyCheckInCopy.respect)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let source = current?.source, !source.isEmpty {
                        Text(source)
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.muted)
                    }
                    if store.isEnabled {
                        TextField(WeeklyCheckInCopy.prompt, text: $note, axis: .vertical)
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
                            .font(.inly(17))
                            .foregroundStyle(HubTheme.fg)
                            .lineLimit(2...5)
                            .padding(14)
                            .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: false)
                            .accessibilityIdentifier("weeklyCheckIn.note")
                        Button(action: complete) {
                            Text(WeeklyCheckInCopy.done)
                                .font(.inly(17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(InlyPalette.mark, in: Capsule())
                                .foregroundStyle(Color.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("weeklyCheckIn.done")
                        Button(WeeklyCheckInCopy.notThisWeek) { setAside() }
                            .font(.inly(15, weight: .medium))
                            .foregroundStyle(HubTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 2)
                            .accessibilityIdentifier("weeklyCheckIn.dismiss")
                        Button(WeeklyCheckInCopy.openBloodbook) {
                            onOpenBloodbook()
                            dismiss()
                        }
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(InlyPalette.mark)
                        .frame(maxWidth: .infinity)
                        #if !INLY_ADMIN
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        #endif
                        .accessibilityIdentifier("weeklyCheckIn.openBloodbook")
                    } else {
                        Text(WeeklyCheckInCopy.offLine)
                            .font(.inly(15))
                            .foregroundStyle(HubTheme.muted)
                    }
                    Toggle("Offer a Bloodbook check-in each Monday", isOn: enabledBinding)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.fg)
                        .tint(InlyPalette.mark)
                        .accessibilityIdentifier("weeklyCheckIn.enabled")
                    historyBlock
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            #if !INLY_ADMIN
            .contentMargins(.bottom, 24, for: .scrollContent)
            #endif
            .background(HubTheme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Logos only (Ry, Nov 29): the Bloodbook mark replaces the title text; VoiceOver keeps the name.
                ToolbarItem(placement: .principal) {
                    Image("LogoBloodbookv2").resizable().scaledToFit()
                        .frame(width: 22, height: 22)
                        .accessibilityLabel(WeeklyCheckInCopy.title)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("weeklyCheckIn.close")
                }
            }
            .onAppear {
                if let existing = current?.note, note.isEmpty { note = existing }
            }
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { store.isEnabled }, set: { store.isEnabled = $0 })
    }

    private var historyBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(WeeklyCheckInCopy.historyTitle)
                .font(.inly(11, weight: .semibold))
                .tracking(1.6)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            if past.isEmpty {
                Text(WeeklyCheckInCopy.emptyHistory)
                    .font(.inly(14))
                    .foregroundStyle(HubTheme.muted)
                    .accessibilityIdentifier("weeklyCheckIn.history.empty")
            } else {
                ForEach(past) { rec in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(weekLabel(rec.monday) + " · " + rec.statusLine)
                            .font(.inly(14, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                        if !rec.note.isEmpty {
                            Text(rec.note)
                                .font(.inly(14))
                                .foregroundStyle(HubTheme.muted)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("weeklyCheckIn.history")
            }
        }
        .padding(.top, 8)
    }

    private func complete() {
        HubHaptics.success()   // pub-profile-popover haptics: the Monday check-in is finished
        store.markCompleted(monday: monday, note: note)
        #if INLY_ADMIN
        InlySICoreHooks.weeklyCheckInCompleted()
        CheckInTracker.shared.record(id: current?.id ?? "bb-week", kind: "bloodbook-weekly", family: "bloodbook-weekly", action: .approved)
        #endif
        dismiss()
    }

    private func setAside() {
        #if !INLY_ADMIN
        CalmHaptics.dull()
        #endif
        store.markDismissed(monday: monday)
        #if INLY_ADMIN
        CheckInTracker.shared.record(id: current?.id ?? "bb-week", kind: "bloodbook-weekly", family: "bloodbook-weekly", action: .ignored)
        #endif
        dismiss()
    }

    private func weekLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = InlyLanguage.uiIsEnglish ? Locale(identifier: "en_US") : InlyLanguage.displayLocale
        f.setLocalizedDateFormatFromTemplate("MMM d")
        let day = f.string(from: date)
        return String(localized: "Week of \(day)", comment: "Weekly check-in history row; the date is a short month and day.")
    }
}

#if !INLY_ADMIN
// MARK: 271074 calm weekly check-in (mockup 05)
// The breathing logo instead of a title bar, one short line, the day arc for "usually free", five mood orbs
// (optional), one underlined field, Done, Not this week, a sky icon for Open Bloodbook, and dots for earlier weeks.
extension WeeklyCheckInView {
    static let calmHeadline = String(localized: "This week")
    static let calmInvitation = String(localized: "A minute, when you're ready.")
    static let calmPrompt = String(localized: "How are you?")

    var calmBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    CalmBreathingHalo(size: 54)
                        .padding(.leading, 4)
                        .padding(.vertical, 8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.calmHeadline)
                            .font(.inlyText(30, weight: .regular, admin: .system(size: 30, weight: .regular, design: .serif)))
                            .foregroundStyle(HubTheme.fg)
                            .accessibilityAddTraits(.isHeader)
                        Text(Self.calmInvitation)
                            .font(.inly(16))
                            .foregroundStyle(HubTheme.muted)
                    }
                    if store.isEnabled {
                        if let rec = current, !rec.source.isEmpty {
                            CalmDayArc(time: rec.scheduledAt)
                        }
                        CalmMoodOrbs(level: Binding(get: { mood }, set: { new in
                            mood = new
                            WeeklyCheckInMood.set(new, for: monday)
                        }))
                        VStack(spacing: 6) {
                            TextField(Self.calmPrompt, text: $note, axis: .vertical)
                                .inlySensitiveInput()
                                .font(.inly(17))
                                .foregroundStyle(HubTheme.fg)
                                .lineLimit(1...4)
                                .accessibilityLabel(WeeklyCheckInCopy.prompt)
                                .accessibilityIdentifier("weeklyCheckIn.note")
                            Rectangle().fill(HubTheme.fg.opacity(0.22)).frame(height: 1)
                        }
                        Button(action: complete) {
                            Text(WeeklyCheckInCopy.done)
                                .font(.inly(17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(InlyPalette.mark, in: Capsule())
                                .foregroundStyle(Color.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("weeklyCheckIn.done")
                        Button(WeeklyCheckInCopy.notThisWeek) { setAside() }
                            .font(.inly(15, weight: .medium))
                            .foregroundStyle(HubTheme.muted)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("weeklyCheckIn.dismiss")
                        HStack {
                            Spacer()
                            Button {
                                HubHaptics.select()
                                onOpenBloodbook()
                                dismiss()
                            } label: {
                                Image(systemName: "cloud.moon")
                                    .font(.inlyText(19, weight: .regular, admin: .system(size: 19, weight: .regular)))
                                    .foregroundStyle(HubTheme.fg)
                                    .frame(width: 48, height: 48)
                                    .overlay(Circle().stroke(HubTheme.fg.opacity(0.25), lineWidth: 1))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(WeeklyCheckInCopy.openBloodbook)
                            .accessibilityIdentifier("weeklyCheckIn.openBloodbook")
                        }
                    } else {
                        Text(WeeklyCheckInCopy.offLine)
                            .font(.inly(15))
                            .foregroundStyle(HubTheme.muted)
                    }
                    HStack(spacing: 12) {
                        Toggle(isOn: Binding(get: { store.isEnabled }, set: { store.isEnabled = $0 })) {
                            Label("Mondays", systemImage: "calendar")
                                .font(.inly(15))
                                .foregroundStyle(HubTheme.fg)
                        }
                        .fixedSize()
                        .tint(InlyPalette.mark)
                        .accessibilityLabel("Offer a Bloodbook check-in each Monday")
                        .accessibilityIdentifier("weeklyCheckIn.enabled")
                        Spacer(minLength: 8)
                        historyDots
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .contentMargins(.bottom, 24, for: .scrollContent)
            .background(HubTheme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("weeklyCheckIn.close")
                }
            }
            .onAppear {
                if let existing = current?.note, note.isEmpty { note = existing }
                if mood == nil { mood = WeeklyCheckInMood.mood(for: monday) }
                CalmHaptics.swell()
                #if DEBUG
                // 271074 test hook: -inlyMoodTap N runs the orb's tap path (haptic + store) after 3 s.
                if UserDefaults.standard.object(forKey: InlySettingsKey.moodTap.rawValue) != nil {
                    let i = UserDefaults.standard.integer(forKey: InlySettingsKey.moodTap.rawValue)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        CalmHaptics.orb(i)
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { mood = i }
                        WeeklyCheckInMood.set(i, for: monday)
                        print("GB33 moodTap \(i) stored=\(String(describing: WeeklyCheckInMood.mood(for: monday)))")
                    }
                }
                #endif
            }
        }
    }

    /// Earlier weeks as dots: filled = done, ring = set aside. VoiceOver reads each week.
    private var historyDots: some View {
        let recent = Array(past.prefix(8))
        return HStack(spacing: 6) {
            ForEach(recent) { rec in
                Circle()
                    .fill(rec.completedAt != nil ? HubTheme.fg.opacity(0.8) : Color.clear)
                    .overlay(Circle().stroke(HubTheme.fg.opacity(0.5), lineWidth: 1))
                    .frame(width: 8, height: 8)
            }
            ForEach(0..<max(0, 8 - recent.count), id: \.self) { _ in
                Circle().stroke(HubTheme.fg.opacity(0.18), lineWidth: 1).frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeeklyCheckInCopy.historyTitle)
        .accessibilityValue(recent.isEmpty ? WeeklyCheckInCopy.emptyHistory
                            : recent.map { weekLabel($0.monday) + ", " + $0.statusLine }.joined(separator: "; "))
        .accessibilityIdentifier(recent.isEmpty ? "weeklyCheckIn.history.empty" : "weeklyCheckIn.history")
    }
}
#endif
