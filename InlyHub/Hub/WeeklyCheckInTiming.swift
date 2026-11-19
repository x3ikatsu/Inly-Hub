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
        var cal = calendar
        cal.firstWeekday = 2 // Monday
        let weekday = cal.component(.weekday, from: now) // 1 = Sunday ... 7 = Saturday
        let daysFromMonday: Int
        if weekday == 1 {
            daysFromMonday = -6
        } else {
            daysFromMonday = 2 - weekday
        }
        let day = cal.startOfDay(for: now)
        return cal.date(byAdding: .day, value: daysFromMonday, to: day) ?? day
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
        // If this Monday's window has already closed and they have not completed, wait until next Monday.
        let thisEnd = clamp(date(monday, hour: latestHour, minute: 0, calendar: calendar).addingTimeInterval(30 * 60), calendar: calendar, monday: monday)
        if now >= thisEnd, !alreadyCompletedThisWeek(lastCompletedAt: signals.lastCompletedAt, now: now, calendar: calendar) {
            monday = nextMonday(after: monday, calendar: calendar)
        } else if alreadyCompletedThisWeek(lastCompletedAt: signals.lastCompletedAt, now: now, calendar: calendar) {
            monday = nextMonday(after: monday, calendar: calendar)
        }

        let learned = learnedMoment(monday: monday, now: now, calendar: calendar, signals: signals)
        let fire: Date
        let source: String
        let confidence: Double
        let usedDefault: Bool
        if let learned {
            fire = learned.date
            source = learned.source
            confidence = learned.confidence
            usedDefault = false
        } else {
            fire = date(monday, hour: defaultHour, minute: defaultMinute, calendar: calendar)
            source = "Default Monday evening window"
            confidence = 0.4
            usedDefault = true
        }

        let windowStart = fire.addingTimeInterval(-15 * 60)
        let windowEnd = fire.addingTimeInterval(TimeInterval((windowMinutes - 15) * 60))
        let start = max(windowStart, date(monday, hour: earliestHour, minute: 0, calendar: calendar))
        let end = min(windowEnd, date(monday, hour: latestHour, minute: 0, calendar: calendar))
        return WeeklyCheckInPlan(
            fireAt: fire,
            windowStart: start,
            windowEnd: max(end, fire.addingTimeInterval(15 * 60)),
            monday: monday,
            source: source,
            confidence: confidence,
            usedDefault: usedDefault
        )
    }

    /// Whether the lock-screen offer should appear now. Monday only, after the window starts,
    /// until the end of the respectful evening (9:30 PM). Mid-week misses wait until next Monday.
    public static func shouldOffer(now: Date, plan: WeeklyCheckInPlan, completed: Bool, calendar: Calendar) -> Bool {
        guard !completed else { return false }
        guard isMonday(now, calendar: calendar) else { return false }
        guard monday(for: now, calendar: calendar) == plan.monday else { return false }
        let early = plan.windowStart.addingTimeInterval(-5 * 60)
        var parts = calendar.dateComponents([.year, .month, .day], from: plan.monday)
        parts.hour = latestHour
        parts.minute = 30
        let latest = calendar.date(from: parts) ?? plan.windowEnd
        return now >= early && now <= latest
    }

    // MARK: - Internals

    private struct Learned {
        var date: Date
        var source: String
        var confidence: Double
    }

    private static func learnedMoment(monday: Date, now: Date, calendar: Calendar, signals: WeeklyCheckInSignals) -> Learned? {
        let samples = (signals.unlocks + signals.freeStarts).filter { date in
            let hour = calendar.component(.hour, from: date)
            return hour >= earliestHour && hour < latestHour && !isQuiet(date, calendar: calendar, quiet: signals.quietMinutes)
        }
        let mondaySamples = samples.filter { isMonday($0, calendar: calendar) }
        let pool = mondaySamples.count >= minSamples ? mondaySamples : samples
        guard pool.count >= minSamples else { return nil }

        // 30-minute buckets, minutes from Monday 00:00 of an abstract day (0...24*60).
        var buckets: [Int: Int] = [:]
        for d in pool {
            let minutes = calendar.component(.hour, from: d) * 60 + calendar.component(.minute, from: d)
            let bucket = (minutes / 30) * 30
            buckets[bucket, default: 0] += 1
        }
        // Prefer times they started a session (they were actually free) by adding those into the same buckets again.
        for d in signals.freeStarts where isAllowed(d, calendar: calendar, quiet: signals.quietMinutes) {
            let minutes = calendar.component(.hour, from: d) * 60 + calendar.component(.minute, from: d)
            let bucket = (minutes / 30) * 30
            buckets[bucket, default: 0] += 1
        }

        let ranked = buckets.keys.sorted { (buckets[$0] ?? 0) > (buckets[$1] ?? 0) }
        for bucket in ranked {
            var minutes = bucket + 10 // a short beat after a typical unlock
            minutes = min(max(minutes, earliestHour * 60), latestHour * 60 - 30)
            // Stay out of hours that usually look dark, so we do not arrive late in a dark room.
            let hour = minutes / 60
            if signals.darkHours.contains(hour), hour >= 20 {
                minutes = min(minutes, 19 * 60 + 30)
            }
            if let quiet = signals.quietMinutes, inQuiet(minutes, quiet) { continue }
            let candidate = date(monday, hour: minutes / 60, minute: minutes % 60, calendar: calendar)
            if overlapsBusy(candidate, busy: signals.busy, calendar: calendar) { continue }
            if isQuiet(candidate, calendar: calendar, quiet: signals.quietMinutes) { continue }
            let mondayBias = mondaySamples.isEmpty ? 0.0 : 0.1
            let count = buckets[bucket] ?? 0
            let confidence = min(0.85, 0.55 + mondayBias + Double(min(count, 6)) * 0.04)
            let label = clockLabel(minutes)
            let source: String
            if !mondaySamples.isEmpty {
                source = "Usually free around \(label) on Mondays"
            } else {
                source = "Usually free around \(label)"
            }
            return Learned(date: candidate, source: source, confidence: confidence)
        }
        return nil
    }

    private static func isAllowed(_ date: Date, calendar: Calendar, quiet: (start: Int, end: Int)?) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= earliestHour && hour < latestHour && !isQuiet(date, calendar: calendar, quiet: quiet)
    }

    private static func isQuiet(_ date: Date, calendar: Calendar, quiet: (start: Int, end: Int)?) -> Bool {
        guard let quiet else { return false }
        let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return inQuiet(minutes, quiet)
    }

    private static func inQuiet(_ minutes: Int, _ quiet: (start: Int, end: Int)) -> Bool {
        if quiet.start == quiet.end { return false }
        if quiet.start < quiet.end {
            return minutes >= quiet.start && minutes < quiet.end
        }
        // Wraps midnight, e.g. 23:00–07:00.
        return minutes >= quiet.start || minutes < quiet.end
    }

    private static func overlapsBusy(_ fire: Date, busy: [WeeklyCheckInBusy], calendar: Calendar) -> Bool {
        let pad: TimeInterval = 10 * 60
        let span = fire.addingTimeInterval(-pad)...fire.addingTimeInterval(20 * 60)
        for event in busy {
            if event.end <= span.lowerBound || event.start >= span.upperBound { continue }
            // All-day or very long blocks still count as busy.
            return true
        }
        _ = calendar
        return false
    }

    private static func date(_ monday: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day], from: monday)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        return calendar.date(from: parts) ?? monday.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    private static func clamp(_ date: Date, calendar: Calendar, monday: Date) -> Date {
        let latest = self.date(monday, hour: latestHour, minute: 30, calendar: calendar)
        return min(date, latest)
    }

    private static func clockLabel(_ minutes: Int) -> String {
        var hour = minutes / 60
        let minute = minutes % 60
        let suffix = hour >= 12 ? "PM" : "AM"
        if hour == 0 { hour = 12 }
        else if hour > 12 { hour -= 12 }
        if minute == 0 { return "\(hour) \(suffix)" }
        return "\(hour):\(String(format: "%02d", minute)) \(suffix)"
    }
}

/// Learn a quiet / sleep window from unlock times: hours that almost never see an unlock.
public enum WeeklyCheckInQuietHours: Sendable {
    /// Returns a wrapping minutes window, or nil when there is not enough history.
    public static func learned(from unlocks: [Date], calendar: Calendar) -> (start: Int, end: Int)? {
        guard unlocks.count >= 8 else { return nil }
        var hours = Array(repeating: 0, count: 24)
        for d in unlocks {
            hours[calendar.component(.hour, from: d)] += 1
        }
        // Longest run of low-unlock hours, preferring overnight.
        var low: [Bool] = hours.map { $0 == 0 }
        // Treat very rare hours as quiet too.
        let maxCount = hours.max() ?? 0
        if maxCount >= 4 {
            low = hours.map { $0 <= max(0, maxCount / 8) }
        }
        var bestStart = 0, bestLen = 0, runStart = 0, runLen = 0
        for i in 0..<48 {
            let h = i % 24
            if low[h] {
                if runLen == 0 { runStart = h }
                runLen += 1
                if runLen > bestLen {
                    bestLen = runLen
                    bestStart = runStart
                }
            } else {
                runLen = 0
            }
        }
        guard bestLen >= 5 else { return nil }
        let start = bestStart * 60
        let endHour = (bestStart + bestLen) % 24
        return (start, endHour * 60)
    }
}
