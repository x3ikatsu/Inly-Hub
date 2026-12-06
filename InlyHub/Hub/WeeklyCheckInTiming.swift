// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device Monday check-in timing for Bloodbook. Pure Foundation: no network, no UI.
// Inly SI picks one moment on Monday from learned on-device patterns, or a default evening window.
// Keep the Hub and InlySICore copies in sync (Tools/WeeklyCheckInEval/check-drift.sh).

import Foundation

/// Signals gathered on this iPhone only. Empty arrays mean "not enough data" and the default window is used.
public struct WeeklyCheckInSignals: Equatable, Sendable {
    /// Times the person unlocked or opened Inly (foreground).
    public var unlocks: [Date]
    /// Times they started a Bloodbook, Calm, or Inly SI session (suggests a free moment).
    public var freeStarts: [Date]
    /// Calendar events, only when the person already granted calendar access. Never requested here.
    public var busy: [WeeklyCheckInBusy]
    /// Learned or Health-derived quiet / sleep window, as minutes from midnight, wrapping overnight if start > end.
    public var quietMinutes: (start: Int, end: Int)?
    /// Adaptive-red dark signal, if known. True means the room looks dark right now, or usually is at this hour.
    public var isDark: Bool?
    /// Hours (0...23) when the room has often looked dark, from earlier on-device observations.
    public var darkHours: [Int]
    public var lastCompletedAt: Date?

    public init(unlocks: [Date] = [], freeStarts: [Date] = [], busy: [WeeklyCheckInBusy] = [],
                quietMinutes: (start: Int, end: Int)? = nil, isDark: Bool? = nil, darkHours: [Int] = [],
                lastCompletedAt: Date? = nil) {
        self.unlocks = unlocks
        self.freeStarts = freeStarts
        self.busy = busy
        self.quietMinutes = quietMinutes
        self.isDark = isDark
        self.darkHours = darkHours
        self.lastCompletedAt = lastCompletedAt
    }

    public static func == (lhs: WeeklyCheckInSignals, rhs: WeeklyCheckInSignals) -> Bool {
        lhs.unlocks == rhs.unlocks
            && lhs.freeStarts == rhs.freeStarts
            && lhs.busy == rhs.busy
            && lhs.quietMinutes?.start == rhs.quietMinutes?.start
            && lhs.quietMinutes?.end == rhs.quietMinutes?.end
            && lhs.isDark == rhs.isDark
            && lhs.darkHours == rhs.darkHours
            && lhs.lastCompletedAt == rhs.lastCompletedAt
    }
}

public struct WeeklyCheckInBusy: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

public struct WeeklyCheckInPlan: Equatable, Sendable {
    public var fireAt: Date
    public var windowStart: Date
    public var windowEnd: Date
    public var monday: Date
    /// Short, person-readable reason. Follows the existing user-copy rule.
    public var source: String
    public var confidence: Double
    public var usedDefault: Bool
}

/// InlySICore capability: choose one Monday moment on this iPhone.
public enum WeeklyCheckInTiming: Sendable {
    /// Default when there is not enough data: Monday 6:30 PM local, in a one-hour window.
    public static let defaultHour = 18
    public static let defaultMinute = 30
    public static let earliestHour = 10
    public static let latestHour = 21
    public static let windowMinutes = 60
    /// At least this many useful timestamps before we leave the default window.
    public static let minSamples = 3

    /// The Monday 00:00 of the week that should host the next (or current) check-in.
    /// Mid-week misses do not roll to Tuesday: time is given back, and the next offer is next Monday.
    public static func monday(for now: Date, calendar: Calendar) -> Date {
        let weekday = calendar.component(.weekday, from: now) // 1 = Sunday ... 7 = Saturday
        let day = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: weekday == 1 ? -6 : 2 - weekday, to: day) ?? day
    }

    public static func nextMonday(after monday: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: 7, to: monday) ?? monday.addingTimeInterval(7 * 86_400)
    }

    /// True when `date` falls on that week's Monday in `calendar`.
    public static func isMonday(_ date: Date, calendar: Calendar) -> Bool {
        calendar.component(.weekday, from: date) == 2
    }

    public static func alreadyCompletedThisWeek(lastCompletedAt: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let last = lastCompletedAt else { return false }
        return monday(for: last, calendar: calendar) == monday(for: now, calendar: calendar)
    }

    public static func plan(now: Date, calendar: Calendar, signals: WeeklyCheckInSignals) -> WeeklyCheckInPlan {
        var monday = monday(for: now, calendar: calendar)
        // If this Monday's window has already closed, or they already completed it, wait until next Monday.
        let thisEnd = min(date(monday, hour: latestHour, minute: 0, calendar: calendar).addingTimeInterval(30 * 60),
                          date(monday, hour: latestHour, minute: 30, calendar: calendar))
        if now >= thisEnd || alreadyCompletedThisWeek(lastCompletedAt: signals.lastCompletedAt, now: now, calendar: calendar) {
            monday = nextMonday(after: monday, calendar: calendar)
        }
        let (fire, source, confidence, usedDefault) = learnedMoment(monday: monday, calendar: calendar, signals: signals)
            .map { ($0.date, $0.source, $0.confidence, false) }
            ?? (date(monday, hour: defaultHour, minute: defaultMinute, calendar: calendar), "Default Monday evening window", 0.4, true)
        let start = max(fire.addingTimeInterval(-15 * 60), date(monday, hour: earliestHour, minute: 0, calendar: calendar))
        let end = min(fire.addingTimeInterval(TimeInterval((windowMinutes - 15) * 60)), date(monday, hour: latestHour, minute: 0, calendar: calendar))
        return WeeklyCheckInPlan(
            fireAt: fire, windowStart: start, windowEnd: max(end, fire.addingTimeInterval(15 * 60)),
            monday: monday, source: source, confidence: confidence, usedDefault: usedDefault
        )
    }

    /// Whether the lock-screen offer should appear now. Monday only, after the window starts,
    /// until the end of the respectful evening (9:30 PM). Mid-week misses wait until next Monday.
    public static func shouldOffer(now: Date, plan: WeeklyCheckInPlan, completed: Bool, calendar: Calendar) -> Bool {
        guard !completed, isMonday(now, calendar: calendar), monday(for: now, calendar: calendar) == plan.monday else { return false }
        let latest = at(plan.monday, hour: latestHour, minute: 30, calendar: calendar) ?? plan.windowEnd
        return now >= plan.windowStart.addingTimeInterval(-5 * 60) && now <= latest
    }

    // MARK: - Internals

    private static func learnedMoment(monday: Date, calendar: Calendar, signals: WeeklyCheckInSignals)
        -> (date: Date, source: String, confidence: Double)? {
        let samples = (signals.unlocks + signals.freeStarts).filter { isAllowed($0, calendar: calendar, quiet: signals.quietMinutes) }
        let mondaySamples = samples.filter { isMonday($0, calendar: calendar) }
        let pool = mondaySamples.count >= minSamples ? mondaySamples : samples
        guard pool.count >= minSamples else { return nil }

        // 30-minute buckets of the minute of day. Times they started a session (they were actually free) count twice.
        var buckets: [Int: Int] = [:]
        for d in pool + signals.freeStarts.filter({ isAllowed($0, calendar: calendar, quiet: signals.quietMinutes) }) {
            buckets[minuteOfDay(d, calendar) / 30 * 30, default: 0] += 1
        }
        for bucket in buckets.keys.sorted(by: { (buckets[$0] ?? 0) > (buckets[$1] ?? 0) }) {
            // A short beat after a typical unlock.
            var minutes = min(max(bucket + 10, earliestHour * 60), latestHour * 60 - 30)
            // Stay out of hours that usually look dark, so we do not arrive late in a dark room.
            if signals.darkHours.contains(minutes / 60), minutes / 60 >= 20 { minutes = min(minutes, 19 * 60 + 30) }
            let candidate = date(monday, hour: minutes / 60, minute: minutes % 60, calendar: calendar)
            if let quiet = signals.quietMinutes, inQuiet(minutes, quiet) { continue }
            if overlapsBusy(candidate, busy: signals.busy) || isQuiet(candidate, calendar: calendar, quiet: signals.quietMinutes) { continue }
            let confidence = min(0.85, 0.55 + (mondaySamples.isEmpty ? 0.0 : 0.1) + Double(min(buckets[bucket] ?? 0, 6)) * 0.04)
            return (candidate, "Usually free around \(clockLabel(minutes))" + (mondaySamples.isEmpty ? "" : " on Mondays"), confidence)
        }
        return nil
    }

    private static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    private static func isAllowed(_ date: Date, calendar: Calendar, quiet: (start: Int, end: Int)?) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= earliestHour && hour < latestHour && !isQuiet(date, calendar: calendar, quiet: quiet)
    }

    private static func isQuiet(_ date: Date, calendar: Calendar, quiet: (start: Int, end: Int)?) -> Bool {
        quiet.map { inQuiet(minuteOfDay(date, calendar), $0) } ?? false
    }

    private static func inQuiet(_ minutes: Int, _ quiet: (start: Int, end: Int)) -> Bool {
        if quiet.start == quiet.end { return false }
        // A window that wraps midnight, e.g. 23:00–07:00, is "after the start or before the end".
        return quiet.start < quiet.end ? minutes >= quiet.start && minutes < quiet.end : minutes >= quiet.start || minutes < quiet.end
    }

    /// All-day or very long blocks still count as busy.
    private static func overlapsBusy(_ fire: Date, busy: [WeeklyCheckInBusy]) -> Bool {
        busy.contains { $0.end > fire.addingTimeInterval(-10 * 60) && $0.start < fire.addingTimeInterval(20 * 60) }
    }

    private static func at(_ monday: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        var parts = calendar.dateComponents([.year, .month, .day], from: monday)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        return calendar.date(from: parts)
    }

    private static func date(_ monday: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        at(monday, hour: hour, minute: minute, calendar: calendar) ?? monday.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    private static func clockLabel(_ minutes: Int) -> String {
        let hour = minutes / 60, minute = minutes % 60
        let clock = "\(hour % 12 == 0 ? 12 : hour % 12)" + (minute == 0 ? "" : ":\(String(format: "%02d", minute))")
        return clock + (hour >= 12 ? " PM" : " AM")
    }
}

/// Learn a quiet / sleep window from unlock times: hours that almost never see an unlock.
public enum WeeklyCheckInQuietHours: Sendable {
    /// Returns a wrapping minutes window, or nil when there is not enough history.
    public static func learned(from unlocks: [Date], calendar: Calendar) -> (start: Int, end: Int)? {
        guard unlocks.count >= 8 else { return nil }
        var hours = Array(repeating: 0, count: 24)
        for d in unlocks { hours[calendar.component(.hour, from: d)] += 1 }
        // Hours with no unlocks are quiet; when there is enough data, very rare hours are quiet too.
        let maxCount = hours.max() ?? 0
        let low = hours.map { $0 <= (maxCount >= 4 ? maxCount / 8 : 0) }
        // Longest run of low-unlock hours (looking across midnight), preferring the earliest.
        var bestStart = 0, bestLen = 0, runStart = 0, runLen = 0
        for i in 0..<48 {
            guard low[i % 24] else { runLen = 0; continue }
            if runLen == 0 { runStart = i % 24 }
            runLen += 1
            if runLen > bestLen { (bestLen, bestStart) = (runLen, runStart) }
        }
        guard bestLen >= 5 else { return nil }
        return (bestStart * 60, (bestStart + bestLen) % 24 * 60)
    }
}
