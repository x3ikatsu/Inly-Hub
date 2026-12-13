// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Work Focus store and monitor for the app. Keys and copy stay in step with InlySICore/WorkFocus.swift.
// Since 18 Nov 2026 (plan item 9) the state lives in the Keychain on this iPhone only (WorkFocusVault: one JSON
// item, AfterFirstUnlockThisDeviceOnly, so the Focus filter still works while the screen is locked, and never in
// a plain backup). The old UserDefaults keys are migrated once and removed only after the Keychain copy reads back.
// InlySICore's WorkFocusState still has its UserDefaults version for its own unit tests; the apps don't use it.

import Foundation
import Intents
import Security
import SwiftUI
import UserNotifications

nonisolated enum WorkFocusCopy {
    static let statusOn = String(localized: "Work Focus is on")
    static let statusOff = String(localized: "Work Focus is off")
    static let afterHoursTitle = String(localized: "After hours")
    static let afterHoursBody = String(localized: "Bloodbook will be here when Work Focus ends.")
    static let afterHoursDetail = String(localized: "Until then, Inly SI can help with planning, timing, or a short reset between tasks.")
    static let talk = String(localized: "Talk to Inly SI")
    static let settingsTitle = String(localized: "Work Focus")
    static let settingsFooter = String(localized: "Add Inly to your Work Focus in the Settings app. While that Focus is on, Inly SI stays practical, Bloodbook waits until after hours, and the Monday Bloodbook check-in is held until Work Focus ends.")
    static let filterTitle = String(localized: "Work Focus")
    static let filterSubtitle = String(localized: "Inly SI stays practical. Bloodbook waits until after hours.")
    static let filterDescription = String(localized: "While this Focus is on, Inly SI helps with planning, timing, and a short reset between tasks. Bloodbook and other horror worlds stay hidden until after hours, and the Monday Bloodbook check-in waits until Work Focus ends.")
    static let focusStatusUsage = String(localized: "Inly uses Focus status only to tell when Work Focus has ended, so Bloodbook and the Monday check-in can come back after hours. This stays on this iPhone.")
    static let modelGuidance = "Work Focus is on. Stay practical: help with planning, timing questions, and a short reset between tasks. Do not bring up Bloodbook, RR, or other horror worlds, and do not offer a scare or a story from those worlds, until after hours."
    static let contextText = "Work Focus is on. Stay practical: planning, timing, and a short reset between tasks. Bloodbook waits until after hours."
    static let eventOn = String(localized: "Work Focus turned on")
    static let eventOff = String(localized: "Work Focus turned off")
    static let eventHeld = String(localized: "Monday Bloodbook check-in held until Work Focus ends")
    static let sourceName = String(localized: "Work Focus filter")
    static let sourceLine = String(localized: "Work Focus filter · Sure")

    static let allUserFacing: [String] = [
        statusOn, statusOff, afterHoursTitle, afterHoursBody, afterHoursDetail, talk,
        settingsTitle, settingsFooter, filterTitle, filterSubtitle, filterDescription,
        focusStatusUsage, modelGuidance, contextText, eventOn, eventOff, eventHeld,
        sourceName, sourceLine
    ]
}

/// Work Focus state in the Keychain. Nonisolated so the persona and the Focus filter can read it anywhere.
nonisolated enum WorkFocusVault {
    struct State: Codable, Equatable, Sendable {
        var active = false
        var activatedAt: Double?
        var source = ""
        var heldMonday: Double?
    }

    static let account = "inly.workFocus.v1"
    private static let legacyKeys = [WorkFocusStore.activeKey, WorkFocusStore.activatedAtKey,
                                     WorkFocusStore.sourceKey, WorkFocusStore.heldMondayKey]
    private static var backend: InlyVault.KeychainBackend { InlyVault.KeychainBackend(service: InlyVault.service) }

    /// Keychain copy, else a not-yet-migrated UserDefaults copy, else off. Migrates when it can.
    static func load() -> State {
        let r = backend.read(account: account)
        if r.status == InlyVaultKeyResolver.errSuccess, let d = r.data, let st = try? JSONDecoder().decode(State.self, from: d) {
            clearLegacy()
            return st
        }
        let legacy = legacyState()
        if let legacy, r.status == InlyVaultKeyResolver.errNotFound, save(legacy) {
            clearLegacy()   // only after the Keychain copy read back identical (save checks)
        }
        return legacy ?? State()
    }

    /// True only when the Keychain holds exactly this state afterwards.
    @discardableResult
    static func save(_ st: State) -> Bool {
        guard let data = try? JSONEncoder().encode(st) else { return false }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: InlyVault.service,
                                    kSecAttrAccount as String: account]
        let update: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound { status = backend.add(data, account: account) }
        guard status == errSecSuccess else { return false }
        let back = backend.read(account: account)
        return back.status == InlyVaultKeyResolver.errSuccess && back.data == data
    }

    /// Anything stored at all (the Keychain item, or old keys not migrated yet).
    static var hasStoredState: Bool {
        backend.read(account: account).status == InlyVaultKeyResolver.errSuccess || legacyState() != nil
    }

    private static func legacyState() -> State? {
        let d = UserDefaults.standard
        guard legacyKeys.contains(where: { d.object(forKey: $0) != nil }) else { return nil }
        var st = State()
        st.active = d.bool(forKey: WorkFocusStore.activeKey)
        st.activatedAt = d.object(forKey: WorkFocusStore.activatedAtKey) != nil ? d.double(forKey: WorkFocusStore.activatedAtKey) : nil
        st.source = d.string(forKey: WorkFocusStore.sourceKey) ?? ""
        st.heldMonday = d.object(forKey: WorkFocusStore.heldMondayKey) != nil ? d.double(forKey: WorkFocusStore.heldMondayKey) : nil
        return st
    }

    private static func clearLegacy() {
        let d = UserDefaults.standard
        for k in legacyKeys where d.object(forKey: k) != nil { d.removeObject(forKey: k) }
    }
}

@MainActor
@Observable
final class WorkFocusStore {
    static let shared = WorkFocusStore()
    /// Old UserDefaults keys, read only to migrate (see WorkFocusVault).
    nonisolated static let activeKey = InlySettingsKey.workFocusActive.rawValue
    nonisolated static let activatedAtKey = InlySettingsKey.workFocusActivatedAt.rawValue
    nonisolated static let sourceKey = InlySettingsKey.workFocusSource.rawValue
    nonisolated static let heldMondayKey = InlySettingsKey.workFocusHeldWeeklyMonday.rawValue
    static let debugKey = InlySettingsKey.workFocus.rawValue

    var isActive: Bool = false
    var activatedAt: Date? = nil
    var source: String = ""
    var weeklyHeldMonday: Date? = nil

    var hidesBloodbook: Bool { isActive }
    var holdsWeeklyBloodbookLiveActivity: Bool { isActive }

    private let defaults = UserDefaults.standard
    private var observer: NSObjectProtocol?

    init() {
        reload()
        observer = NotificationCenter.default.addObserver(forName: Notification.Name("inly.workFocus.didChange"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// The last state read or written. Changes made while the Keychain can't be written stay here and are
    /// written on the next change (never to UserDefaults).
    private var persisted = WorkFocusVault.State()

    func reload() {
        persisted = WorkFocusVault.load()
        let active: Bool
        #if DEBUG
        if defaults.object(forKey: Self.debugKey) != nil {
            active = defaults.bool(forKey: Self.debugKey)
        } else {
            active = persisted.active
        }
        #else
        active = persisted.active
        #endif
        isActive = active
        if active, let at = persisted.activatedAt {
            activatedAt = Date(timeIntervalSince1970: at)
        } else {
            activatedAt = nil
        }
        source = persisted.source
        weeklyHeldMonday = persisted.heldMonday.map { Date(timeIntervalSince1970: $0) }
    }

    private func write(_ change: (inout WorkFocusVault.State) -> Void) {
        var next = persisted
        change(&next)
        persisted = next
        WorkFocusVault.save(next)
    }

    /// Apply a Focus-filter, debug, or system change. Returns true when the active flag flipped.
    @discardableResult
    func apply(active: Bool, source: String, at: Date = Date()) -> Bool {
        let before = isActive
        let hadActivatedAt = activatedAt != nil
        write { st in
            st.active = active
            st.source = source
            if active {
                if !hadActivatedAt || !before { st.activatedAt = at.timeIntervalSince1970 }
            } else {
                st.activatedAt = nil
            }
        }
        applyPersisted()
        if before != isActive {
            NotificationCenter.default.post(name: Notification.Name("inly.workFocus.didChange"), object: nil, userInfo: ["active": isActive])
            #if INLY_ADMIN
            InlySICoreHooks.workFocusChanged(active: isActive)
            #endif
        }
        return before != isActive
    }

    func markWeeklyHeld(monday: Date) {
        write { $0.heldMonday = monday.timeIntervalSince1970 }
        weeklyHeldMonday = monday
    }

    func clearWeeklyHeld() {
        write { $0.heldMonday = nil }
        weeklyHeldMonday = nil
    }

    /// Drops the in-memory copy after the Keychain item is gone. Does not write a new one.
    func discardForErase() {
        persisted = WorkFocusVault.State()
        isActive = false
        activatedAt = nil
        source = ""
        weeklyHeldMonday = nil
        for key in [Self.activeKey, Self.activatedAtKey, Self.sourceKey, Self.heldMondayKey] {
            defaults.removeObject(forKey: key)
        }
    }

    /// Re-derive the published values from `persisted` without another Keychain read.
    private func applyPersisted() {
        let active: Bool
        #if DEBUG
        active = defaults.object(forKey: Self.debugKey) != nil ? defaults.bool(forKey: Self.debugKey) : persisted.active
        #else
        active = persisted.active
        #endif
        isActive = active
        activatedAt = (active ? persisted.activatedAt : nil).map { Date(timeIntervalSince1970: $0) }
        source = persisted.source
        weeklyHeldMonday = persisted.heldMonday.map { Date(timeIntervalSince1970: $0) }
    }

    /// After Work Focus ends, release a held Monday offer only if it is still that Monday local time.
    func shouldReleaseHeldWeekly(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard !isActive, let monday = weeklyHeldMonday else { return nil }
        guard WeeklyCheckInTiming.isMonday(now, calendar: calendar) else { return nil }
        guard WeeklyCheckInTiming.monday(for: now, calendar: calendar) == calendar.startOfDay(for: monday) else { return nil }
        return monday
    }
}

enum WorkFocusMonitor {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        #if DEBUG
        if UserDefaults.standard.object(forKey: WorkFocusStore.debugKey) != nil {
            Task { @MainActor in
                WorkFocusStore.shared.apply(
                    active: UserDefaults.standard.bool(forKey: WorkFocusStore.debugKey),
                    source: "debug"
                )
            }
        }
        #endif
        // iOS has no Focus-change notification for apps. Turning on arrives through SetFocusFilterIntent;
        // re-read INFocusStatusCenter whenever Inly comes to the foreground so a finished Focus is cleared.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { refreshFromSystem() }
        }
    }

    @MainActor
    static func refreshFromSystem() {
        let status = INFocusStatusCenter.default
        // Only clear. Turning on happens through SetFocusFilterIntent, so a different Focus (Sleep, Personal)
        // never puts Inly into Work Focus by itself.
        if status.authorizationStatus == .authorized, status.focusStatus.isFocused == false {
            WorkFocusStore.shared.apply(active: false, source: "focus-status")
        }
    }

    /// Ask for Focus status only after the person has used the Inly Work Focus filter, so the first launch is quiet.
    @MainActor
    static func requestFocusStatusIfNeeded() {
        let used = WorkFocusVault.hasStoredState
            || WorkFocusStore.shared.source == "focus-filter"
        guard used else { return }
        #if DEBUG && !INLY_ADMIN
        // 271074 screenshot hook: -inlyNoFocusAsk YES keeps the system Focus prompt off the sim screenshots.
        if UserDefaults.standard.bool(forKey: InlySettingsKey.noFocusAsk.rawValue) { return }
        #endif
        let center = INFocusStatusCenter.default
        if center.authorizationStatus == .notDetermined {
            center.requestAuthorization { _ in
                DispatchQueue.main.async { refreshFromSystem() }
            }
        } else {
            refreshFromSystem()
        }
    }
}

struct WorkFocusHost: ViewModifier {
    @State private var store = WorkFocusStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastActive: Bool?

    func body(content: Content) -> some View {
        content
            .onAppear {
                WorkFocusMonitor.install()
                Task { await syncWeekly(from: lastActive, to: store.isActive) }
                lastActive = store.isActive
            }
            .onChange(of: store.isActive) { was, now in
                Task { await syncWeekly(from: was, to: now) }
                lastActive = now
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    WorkFocusMonitor.refreshFromSystem()
                    store.reload()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("inly.workFocus.didChange"))) { _ in
                store.reload()
            }
    }

    /// Hold or release the Monday Bloodbook Live Activity without editing the weekly check-in worker's files.
    @MainActor
    private func syncWeekly(from previous: Bool?, to active: Bool) async {
        let checkins = WeeklyCheckInStore.shared
        if active {
            let now = Date()
            let calendar = Calendar.current
            let isDark = WeeklyCheckInScheduler.currentDarkSignal(now: now, calendar: calendar, store: checkins)
            let signals = WeeklyCheckInSignalsFactory.make(store: checkins, now: now, calendar: calendar, isDark: isDark)
            let plan = WeeklyCheckInTiming.plan(now: now, calendar: calendar, signals: signals)
            let rec = checkins.record(for: plan.monday, calendar: calendar)
            let due = WeeklyCheckInLiveActivity.isActive()
                || WeeklyCheckInTiming.shouldOffer(now: now, plan: plan, completed: rec?.completedAt != nil, calendar: calendar)
            if due {
                store.markWeeklyHeld(monday: plan.monday)
                #if INLY_ADMIN
                InlySICoreHooks.workFocusHeldWeeklyCheckIn()
                #endif
            }
            await WeeklyCheckInLiveActivity.end()
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: [WeeklyCheckInStore.notificationId] + WeeklyCheckInStore.retiredDailyIds
            )
        } else if previous == true {
            await WeeklyCheckInScheduler.reschedule(from: checkins)
            if let _ = store.shouldReleaseHeldWeekly(), WeeklyCheckInLiveActivity.isActive() == false {
                let now = Date()
                let calendar = Calendar.current
                let isDark = WeeklyCheckInScheduler.currentDarkSignal(now: now, calendar: calendar, store: checkins)
                let signals = WeeklyCheckInSignalsFactory.make(store: checkins, now: now, calendar: calendar, isDark: isDark)
                let plan = WeeklyCheckInTiming.plan(now: now, calendar: calendar, signals: signals)
                checkins.markOffered(monday: plan.monday, at: now, calendar: calendar)
                await WeeklyCheckInLiveActivity.start(plan: plan)
                NotificationCenter.default.post(name: .inlyOpenWeeklyCheckIn, object: "offer")
            }
            store.clearWeeklyHeld()
        }
    }
}
