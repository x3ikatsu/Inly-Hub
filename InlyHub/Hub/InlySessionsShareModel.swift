// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// What the "Your sessions" share card shows. Pure Foundation, so it is tested on Linux and iOS alike.
//
// "Your sessions" lists this user's own app sessions (when each began and how long it ran), never what was said.
// The card carries ONLY aggregates of those two real facts: how many sessions, how much time, the days they fell on.
// It has no field for a house, device, city, IP, passkey or security-key ID, token, account ID, memory, Bloodbook pin,
// location, Stay data, or chat text, so none of those can reach the picture. Built on the phone, shared only when the
// user taps Share, through the system share sheet. No network.

import Foundation

nonisolated struct InlySessionsShareStats: Equatable, Sendable {
    nonisolated struct Day: Equatable, Sendable, Identifiable {
        var day: Date          // start of that local day
        var seconds: Double    // real time that day (may be a real zero inside the tracked range)
        var id: Date { day }
        var minutes: Double { seconds / 60 }
    }

    var sessionCount: Int
    var totalSeconds: Double
    /// First and last day that has a session.
    var firstDay: Date?
    var lastDay: Date?
    /// The last 7 days, but never earlier than the first tracked day: no invented days before the user had any.
    var week: [Day]
    /// Whether each of up to the last 28 tracked days had a session (oldest first), same rule: nothing before day one.
    var consistency: [Day]
    /// Days in a row with a session, ending today (or yesterday, so it does not read 0 before today's first session).
    var streakDays: Int
    /// Sessions that fell inside `week`, and the time in it.
    var weekSessions: Int
    var weekSeconds: Double

    var isEmpty: Bool { sessionCount == 0 }

    /// Consistency dots: up to 28 across the card's inner width (card 360 pt minus 28 pt padding each side = 304 pt).
    static let maxConsistencyDays = 28
    static let consistencyDot: Double = 6.5
    static let consistencyGap: Double = 3.5
    static let cardInnerWidth: Double = 304
    static var consistencyRowWidth: Double { Double(maxConsistencyDays) * consistencyDot + Double(maxConsistencyDays - 1) * consistencyGap }

    static func make(_ sessions: [(start: Date, duration: TimeInterval)], now: Date = Date(),
                     calendar: Calendar = .current) -> InlySessionsShareStats {
        let real = sessions.filter { $0.duration.isFinite && $0.duration >= 0 }
        guard !real.isEmpty else {
            return InlySessionsShareStats(sessionCount: 0, totalSeconds: 0, firstDay: nil, lastDay: nil, week: [],
                                          consistency: [], streakDays: 0, weekSessions: 0, weekSeconds: 0)
        }
        let today = calendar.startOfDay(for: now)
        var perDay: [Date: Double] = [:]
        for s in real { perDay[calendar.startOfDay(for: s.start), default: 0] += s.duration }
        let days = perDay.keys.sorted()
        let first = days.first!, last = days.last!

        func back(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today) ?? today }
        func range(from lower: Date, to upper: Date) -> [Day] {
            var out: [Day] = []
            var d = lower
            while d <= upper {
                out.append(Day(day: d, seconds: perDay[d] ?? 0))
                guard let n = calendar.date(byAdding: .day, value: 1, to: d) else { break }
                d = n
            }
            return out
        }
        let weekStart = max(first, back(6))
        let monthStart = max(first, back(Self.maxConsistencyDays - 1))
        let week = weekStart <= today ? range(from: weekStart, to: today) : []
        let consistency = monthStart <= today ? range(from: monthStart, to: today) : []

        // Streak: count back from today (or yesterday) while each day has a session.
        var streak = 0
        var cursor = perDay[today] != nil ? today : back(1)
        while perDay[cursor] != nil {
            streak += 1
            guard let p = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = p
        }
        let weekSet = Set(week.map(\.day))
        let weekSessions = real.filter { weekSet.contains(calendar.startOfDay(for: $0.start)) }.count
        return InlySessionsShareStats(
            sessionCount: real.count, totalSeconds: real.reduce(0) { $0 + $1.duration },
            firstDay: first, lastDay: last, week: week, consistency: consistency, streakDays: streak,
            weekSessions: weekSessions, weekSeconds: week.reduce(0) { $0 + $1.seconds })
    }

    /// "42 h 10 m", "12 m", "under 1 m".
    static func durationText(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if seconds > 0 && m == 0 { return "under 1 m" }
        if m < 60 { return "\(m) m" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) m"
    }

    /// One plain sentence for the caption and VoiceOver. Only the numbers on the card.
    var summary: String {
        guard !isEmpty else { return String(localized: "No sessions yet.") }
        let total = Self.durationText(totalSeconds)
        var s = sessionCount == 1
            ? String(localized: "1 session, \(total) in total")
            : String(localized: "\(sessionCount) sessions, \(total) in total", comment: "Share caption and VoiceOver. Plural: needs one/few/many/other in Russian.")
        if streakDays > 1 { s += String(localized: ", a \(streakDays)-day streak", comment: "Appended to the share caption. Plural: needs one/few/many/other in Russian.") }
        return s + "."
    }
}
