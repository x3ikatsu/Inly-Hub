// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Command-line catalog and calendar tests. Compiled only with INLY_DAILY_TEST_MAIN.
// See Daily/INTEGRATION.md.

#if INLY_DAILY_TEST_MAIN
import Foundation

@main
enum DailyTestMain {
    @MainActor
    static func main() throws {
        let args = CommandLine.arguments
        let wordURL = urlFlag("--words", args: args) ?? defaultResource("WordOfTheDay")
        let personURL = urlFlag("--people", args: args) ?? defaultResource("PersonOfTheDay")
        guard let wordURL, let personURL else {
            fputs("DailyTestMain: missing WordOfTheDay.json or PersonOfTheDay.json\n", stderr)
            exit(2)
        }
        let words = DailyStore.decodeWords(from: wordURL)
        let people = DailyStore.decodePeople(from: personURL)
        let issues = DailyValidation.validate(words: words, people: people)
        if !issues.isEmpty {
            for issue in issues {
                fputs("\(issue.path): \(issue.message)\n", stderr)
            }
            fputs("DailyTestMain: \(issues.count) catalog issue(s)\n", stderr)
            exit(1)
        }

        var failures = 0
        func expect(_ condition: Bool, _ message: String) {
            if !condition {
                fputs("FAIL \(message)\n", stderr)
                failures += 1
            }
        }

        expect(DailyCalendar.entryIndex(month: 1, day: 1, count: 365) == 0, "Jan 1 should be 0")
        expect(DailyCalendar.entryIndex(month: 12, day: 31, count: 365) == 364, "Dec 31 should be 364")
        expect(DailyCalendar.entryIndex(month: 2, day: 29, count: 365) == DailyCalendar.entryIndex(month: 2, day: 28, count: 365), "leap day shares Feb 28")
        expect(DailyCalendar.entryIndex(month: 3, day: 1, count: 365) == DailyCalendar.entryIndex(month: 2, day: 28, count: 365) + 1, "Mar 1 follows Feb 28")

        let ny = TimeZone(identifier: "America/New_York")!
        let paris = TimeZone(identifier: "Europe/Paris")!
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = ny
        var parisCal = Calendar(identifier: .gregorian)
        parisCal.timeZone = paris
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 16
        comps.hour = 22
        comps.minute = 30
        let instant = nyCal.date(from: comps)!
        let nyIndex = DailyCalendar.entryIndex(for: instant, calendar: nyCal, count: 365)
        let parisIndex = DailyCalendar.entryIndex(for: instant, calendar: parisCal, count: 365)
        expect(nyIndex == DailyCalendar.entryIndex(month: 11, day: 16, count: 365), "NY 16 Nov 22:30 is still 16 Nov")
        expect(parisIndex == DailyCalendar.entryIndex(month: 11, day: 17, count: 365), "Paris is already 17 Nov")
        expect(nyIndex != parisIndex, "time zones can disagree near midnight")

        let a = DailyCalendar.entryIndex(for: nyCal.date(from: DateComponents(year: 2025, month: 11, day: 16, hour: 10))!, calendar: nyCal, count: 365)
        let b = DailyCalendar.entryIndex(for: nyCal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))!, calendar: nyCal, count: 365)
        expect(a == b, "same month-day is stable across years")

        let store = DailyStore(words: words, people: people)
        let date = nyCal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))!
        expect(store.word(on: date, calendar: nyCal)?.id == store.word(on: date, calendar: nyCal)?.id, "word pick is deterministic")
        expect(store.person(on: date, calendar: nyCal)?.id == store.person(on: date, calendar: nyCal)?.id, "person pick is deterministic")
        expect(store.word(on: date, calendar: nyCal) != nil, "word exists")
        expect(store.person(on: date, calendar: nyCal) != nil, "person exists")

        if failures > 0 {
            fputs("DailyTestMain: \(failures) calendar/store failure(s)\n", stderr)
            exit(1)
        }
        print("DailyTestMain: 365 words, 365 people, all validity checks and date-selection tests passed.")
    }

    static func urlFlag(_ name: String, args: [String]) -> URL? {
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    static func defaultResource(_ name: String) -> URL? {
        let candidates = [
            URL(fileURLWithPath: "Resources/\(name).json"),
            URL(fileURLWithPath: "\(name).json"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(name).json")
        ]
        return candidates.first { FileManager.default.isReadableFile(atPath: $0.path) }
    }
}
#endif
