// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Work Focus: an on-device context signal. When the iOS Work Focus filter is on, Inly SI stays practical
// and Bloodbook waits until after hours. Pure Foundation: no network, no UI.

import Foundation

/// User-facing and model-facing copy. None of these strings contain the word "steady".
public enum WorkFocusCopy: Sendable {
    public static let statusOn = "Work Focus is on"
    public static let statusOff = "Work Focus is off"
    public static let afterHoursTitle = "After hours"
    public static let afterHoursBody = "Bloodbook will be here when Work Focus ends."
    public static let afterHoursDetail = "Until then, Inly SI can help with planning, timing, or a short reset between tasks."
    public static let talk = "Talk to Inly SI"
    public static let settingsTitle = "Work Focus"
    public static let settingsFooter = "Add Inly to your Work Focus in the Settings app. While that Focus is on, Inly SI stays practical, Bloodbook waits until after hours, and the Monday Bloodbook check-in is held until Work Focus ends."
    public static let filterTitle = "Work Focus"
    public static let filterSubtitle = "Inly SI stays practical. Bloodbook waits until after hours."
    public static let filterDescription = "While this Focus is on, Inly SI helps with planning, timing, and a short reset between tasks. Bloodbook and other horror worlds stay hidden until after hours, and the Monday Bloodbook check-in waits until Work Focus ends."
    public static let focusStatusUsage = "Inly uses Focus status only to tell when Work Focus has ended, so Bloodbook and the Monday check-in can come back after hours. This stays on this iPhone."
    public static let modelGuidance = "Work Focus is on. Stay practical: help with planning, timing questions, and a short reset between tasks. Do not bring up Bloodbook, RR, or other horror worlds, and do not offer a scare or a story from those worlds, until after hours."
    public static let contextText = "Work Focus is on. Stay practical: planning, timing, and a short reset between tasks. Bloodbook waits until after hours."
    public static let eventOn = "Work Focus turned on"
    public static let eventOff = "Work Focus turned off"
    public static let eventHeld = "Monday Bloodbook check-in held until Work Focus ends"
    public static let sourceName = "Work Focus filter"
    public static let sourceLine = "Work Focus filter · Sure"

    public static let allUserFacing: [String] = [
        statusOn, statusOff, afterHoursTitle, afterHoursBody, afterHoursDetail, talk,
        settingsTitle, settingsFooter, filterTitle, filterSubtitle, filterDescription,
        focusStatusUsage, modelGuidance, contextText, eventOn, eventOff, eventHeld,
        sourceName, sourceLine
    ]

    public static var containsBannedWord: Bool {
        allUserFacing.contains { $0.localizedCaseInsensitiveContains("steady") }
    }
}

public struct WorkFocusSnapshot: Equatable, Sendable {
    public var isActive: Bool
    public var activatedAt: Date?
    public var source: String
    /// The Monday (start of day) whose Bloodbook Live Activity was held because Work Focus was on.
    public var weeklyHeldMonday: Date?

    public init(isActive: Bool = false, activatedAt: Date? = nil, source: String = "", weeklyHeldMonday: Date? = nil) {
        self.isActive = isActive
        self.activatedAt = activatedAt
        self.source = source
        self.weeklyHeldMonday = weeklyHeldMonday
    }
}

/// On-device Work Focus flag, shared by the Focus filter intent, the app, and InlySICore.
/// Persistence is UserDefaults on this iPhone only. Nothing leaves the device.
public final class WorkFocusState: @unchecked Sendable {
    public static let shared = WorkFocusState()
    public static let activeKey = "inly.workFocus.active"
    public static let activatedAtKey = "inly.workFocus.activatedAt"
    public static let sourceKey = "inly.workFocus.source"
    public static let heldMondayKey = "inly.workFocus.heldWeeklyMonday"
    /// DEBUG launch argument (`-inlyWorkFocus YES` / `NO`). Overrides the persisted flag when present.
    public static let debugKey = "inlyWorkFocus"
    public static let didChange = Notification.Name("inly.workFocus.didChange")

    private let lock = NSLock()
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var snapshot: WorkFocusSnapshot {
        lock.lock(); defer { lock.unlock() }
        return currentUnlocked()
    }

    public var isActive: Bool { snapshot.isActive }

    public var hidesBloodbook: Bool { isActive }

    public var holdsWeeklyBloodbookLiveActivity: Bool { isActive }

    /// Apply a Focus-filter or debug change. Returns true when the active flag actually flipped.
    @discardableResult
    public func apply(active: Bool, source: String, at: Date = Date()) -> Bool {
        lock.lock()
        let before = currentUnlocked()
        // A debug launch argument wins for this process until it is cleared.
        if debugOverrideUnlocked() != nil, source != "debug" && !source.hasPrefix("test") {
            lock.unlock()
            return false
        }
        defaults.set(active, forKey: Self.activeKey)
        defaults.set(source, forKey: Self.sourceKey)
        if active {
            if before.activatedAt == nil || !before.isActive {
                defaults.set(at.timeIntervalSince1970, forKey: Self.activatedAtKey)
            }
        } else {
            defaults.removeObject(forKey: Self.activatedAtKey)
        }
        let changed = before.isActive != active
        lock.unlock()
        if changed {
            NotificationCenter.default.post(name: Self.didChange, object: nil, userInfo: ["active": active])
        }
        return changed
    }

    public func markWeeklyHeld(monday: Date) {
        lock.lock(); defer { lock.unlock() }
        defaults.set(monday.timeIntervalSince1970, forKey: Self.heldMondayKey)
    }

    public func clearWeeklyHeld() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: Self.heldMondayKey)
    }

    /// After Work Focus ends, release a held Monday offer only if it is still that Monday local time.
    /// Mid-week misses do not roll to Tuesday: time is given back, and the next offer is next Monday.
    public func shouldReleaseHeldWeekly(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let snap = snapshot
        guard !snap.isActive, let monday = snap.weeklyHeldMonday else { return nil }
        guard WeeklyCheckInTiming.isMonday(now, calendar: calendar) else { return nil }
        guard WeeklyCheckInTiming.monday(for: now, calendar: calendar) == calendar.startOfDay(for: monday) else { return nil }
        return monday
    }

    public func contextLine() -> CoreContextLine? {
        guard isActive else { return nil }
        return CoreContextLine(
            text: WorkFocusCopy.contextText,
            domain: .usage,
            source: .workFocus,
            confidence: 1,
            factId: nil,
            eventId: nil
        )
    }

    public func resetForTests() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: Self.activeKey)
        defaults.removeObject(forKey: Self.activatedAtKey)
        defaults.removeObject(forKey: Self.sourceKey)
        defaults.removeObject(forKey: Self.heldMondayKey)
        defaults.removeObject(forKey: Self.debugKey)
    }

    private func currentUnlocked() -> WorkFocusSnapshot {
        let active: Bool
        if let debug = debugOverrideUnlocked() {
            active = debug
        } else {
            active = defaults.bool(forKey: Self.activeKey)
        }
        let activated: Date?
        if active, defaults.object(forKey: Self.activatedAtKey) != nil {
            activated = Date(timeIntervalSince1970: defaults.double(forKey: Self.activatedAtKey))
        } else {
            activated = nil
        }
        let held: Date?
        if defaults.object(forKey: Self.heldMondayKey) != nil {
            held = Date(timeIntervalSince1970: defaults.double(forKey: Self.heldMondayKey))
        } else {
            held = nil
        }
        return WorkFocusSnapshot(
            isActive: active,
            activatedAt: activated,
            source: defaults.string(forKey: Self.sourceKey) ?? "",
            weeklyHeldMonday: held
        )
    }

    private func debugOverrideUnlocked() -> Bool? {
        #if DEBUG
        if defaults.object(forKey: Self.debugKey) != nil {
            return defaults.bool(forKey: Self.debugKey)
        }
        #endif
        return nil
    }
}

public enum WorkFocusContext: Sendable {
    /// Features whose answers should stay practical and not draw on Bloodbook or RR while Work Focus is on.
    public static let practicalReaders: Set<CoreFeature> = [
        .chat, .forYou, .shapedAnswers, .livePicture, .headlineCheckIns, .weeklyCheckIn
    ]

    public static func withholdStory(from reader: CoreFeature, workFocusOn: Bool) -> Bool {
        guard workFocusOn else { return false }
        return practicalReaders.contains(reader)
    }
}
