// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

import Foundation

/// A curated Word of the Day. Every field is required and non-empty.
nonisolated struct WordOfTheDayEntry: Codable, Equatable, Identifiable, Hashable, Sendable {
    let id: String
    let word: String
    let pronunciation: String
    let partOfSpeech: String
    let definition: String
    let origin: String
    let prompt: String
}

/// A curated Person of the Day. `quote` is present only when the attribution is well-documented.
nonisolated struct PersonOfTheDayEntry: Codable, Equatable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let years: String
    let who: String
    let story: String
    let quote: String?
    let sourceURL: URL

    private enum CodingKeys: String, CodingKey {
        case id, name, years, who, story, quote, sourceURL
    }

    init(id: String, name: String, years: String, who: String, story: String, quote: String?, sourceURL: URL) {
        self.id = id
        self.name = name
        self.years = years
        self.who = who
        self.story = story
        self.quote = quote
        self.sourceURL = sourceURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        years = try c.decode(String.self, forKey: .years)
        who = try c.decode(String.self, forKey: .who)
        story = try c.decode(String.self, forKey: .story)
        sourceURL = try c.decode(URL.self, forKey: .sourceURL)
        if let raw = try c.decodeIfPresent(String.self, forKey: .quote) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            quote = trimmed.isEmpty ? nil : trimmed
        } else {
            quote = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(years, forKey: .years)
        try c.encode(who, forKey: .who)
        try c.encode(story, forKey: .story)
        try c.encode(sourceURL, forKey: .sourceURL)
        if let quote {
            try c.encode(quote, forKey: .quote)
        }
    }
}

/// Catalog payloads. The bundled JSON is a top-level array, or an object with a matching key.
nonisolated struct DailyWordCatalog: Codable, Sendable {
    var words: [WordOfTheDayEntry]
}

nonisolated struct DailyPersonCatalog: Codable, Sendable {
    var people: [PersonOfTheDayEntry]
}

/// Deterministic, local-calendar selection for a 365-entry catalog.
///
/// The pick follows the user's calendar and time zone, not UTC. A given
/// month and day maps to the same index every year, so everyone in that
/// time zone sees the same entry on that civil date. February 29 shares
/// February 28 so a leap day does not shift the rest of the year.
nonisolated enum DailyCalendar {
    /// Days in each month of a non-leap year.
    private static let monthLengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    /// Exclusive prefix sums of `monthLengths`.
    private static let leading = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]

    /// An index in `0 ..< count` for `date` in `calendar`.
    static func entryIndex(for date: Date, calendar: Calendar, count: Int) -> Int {
        precondition(count > 0, "Daily catalog count must be positive")
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return entryIndex(month: month, day: day, count: count)
    }

    /// Pure month-day mapping, useful in tests without constructing dates.
    static func entryIndex(month: Int, day: Int, count: Int) -> Int {
        precondition(count > 0, "Daily catalog count must be positive")
        let m = min(max(month, 1), 12)
        let cap = monthLengths[m - 1]
        let d: Int
        if m == 2 && day >= 29 {
            d = 28
        } else {
            d = min(max(day, 1), cap)
        }
        let dayOfYear = leading[m - 1] + d // 1...365
        return (dayOfYear - 1) % count
    }

    /// Formats a short uppercase date, e.g. "16 NOV 26", matching Inly feed dates.
    static func feedDateText(for date: Date, calendar: Calendar) -> String {
        if !InlyLanguage.uiIsEnglish {
            // Same fields in the screen language's own order and month names ("13 дек. 26").
            let f = InlyLanguage.dateFormatter(english: "d MMM yy", template: "dMMMyy", calendar: calendar, timeZone: calendar.timeZone)
            return f.string(from: date).uppercased()
        }
        let day = calendar.component(.day, from: date)
        let monthIndex = calendar.component(.month, from: date)
        let year = calendar.component(.year, from: date)
        let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let mon = months[min(max(monthIndex, 1), 12) - 1]
        let yy = year % 100
        return "\(day) \(mon) \(String(format: "%02d", yy))"
    }
}
