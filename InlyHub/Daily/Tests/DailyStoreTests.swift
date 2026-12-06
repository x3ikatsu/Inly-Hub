// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Compiled only when INLY_DAILY_UNIT_TESTS is set, so the app target stays clean.
// See Daily/INTEGRATION.md for adding a test target.

#if INLY_DAILY_UNIT_TESTS
import Foundation
import Testing

@Suite("Daily calendar selection")
struct DailyCalendarTests {
    private func calendar(_ identifier: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = identifier
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 15, zone: TimeZone) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.date(from: comps)!
    }

    @Test func monthDayIsStableAcrossYears() {
        #expect(DailyCalendar.entryIndex(month: 11, day: 16, count: 365) == DailyCalendar.entryIndex(month: 11, day: 16, count: 365))
        let ny = TimeZone(identifier: "America/New_York")!
        let cal = calendar(ny)
        let a = DailyCalendar.entryIndex(for: date(2025, 11, 16, zone: ny), calendar: cal, count: 365)
        let b = DailyCalendar.entryIndex(for: date(2026, 11, 16, zone: ny), calendar: cal, count: 365)
        let c = DailyCalendar.entryIndex(for: date(2027, 11, 16, zone: ny), calendar: cal, count: 365)
        #expect(a == b)
        #expect(b == c)
        #expect(a == DailyCalendar.entryIndex(month: 11, day: 16, count: 365))
    }

    @Test func januaryFirstIsIndexZero() {
        #expect(DailyCalendar.entryIndex(month: 1, day: 1, count: 365) == 0)
    }

    @Test func decemberThirtyFirstIsLastIndex() {
        #expect(DailyCalendar.entryIndex(month: 12, day: 31, count: 365) == 364)
    }

    @Test func leapDaySharesFebruaryTwentyEighth() {
        let leap = DailyCalendar.entryIndex(month: 2, day: 29, count: 365)
        let eve = DailyCalendar.entryIndex(month: 2, day: 28, count: 365)
        #expect(leap == eve)
        #expect(DailyCalendar.entryIndex(month: 3, day: 1, count: 365) == eve + 1)
        let chicago = TimeZone(identifier: "America/Chicago")!
        let cal = calendar(chicago)
        let feb29 = DailyCalendar.entryIndex(for: date(2024, 2, 29, zone: chicago), calendar: cal, count: 365)
        let feb28 = DailyCalendar.entryIndex(for: date(2024, 2, 28, zone: chicago), calendar: cal, count: 365)
        #expect(feb29 == feb28)
        // March 1 must not shift in a leap year relative to a non-leap year.
        let leapMar = DailyCalendar.entryIndex(for: date(2024, 3, 1, zone: chicago), calendar: cal, count: 365)
        let commonMar = DailyCalendar.entryIndex(for: date(2025, 3, 1, zone: chicago), calendar: cal, count: 365)
        #expect(leapMar == commonMar)
    }

    @Test func pickUsesTheUsersTimeZone() {
        let ny = TimeZone(identifier: "America/New_York")!
        let paris = TimeZone(identifier: "Europe/Paris")!
        // 16 Nov 2026 22:30 in New York is already 17 Nov in Paris.
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 16
        comps.hour = 22
        comps.minute = 30
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = ny
        let instant = nyCal.date(from: comps)!
        let nyIndex = DailyCalendar.entryIndex(for: instant, calendar: calendar(ny), count: 365)
        let parisIndex = DailyCalendar.entryIndex(for: instant, calendar: calendar(paris), count: 365)
        #expect(nyIndex == DailyCalendar.entryIndex(month: 11, day: 16, count: 365))
        #expect(parisIndex == DailyCalendar.entryIndex(month: 11, day: 17, count: 365))
        #expect(nyIndex != parisIndex)
    }

    @Test func sameCalendarDateIsDeterministic() {
        let zone = TimeZone(identifier: "America/New_York")!
        let cal = calendar(zone)
        let first = date(2026, 7, 4, hour: 0, zone: zone)
        let last = date(2026, 7, 4, hour: 23, zone: zone)
        #expect(DailyCalendar.entryIndex(for: first, calendar: cal, count: 365) == DailyCalendar.entryIndex(for: last, calendar: cal, count: 365))
    }
}

@Suite("Daily catalog validity")
struct DailyCatalogTests {
    private var catalogs: (words: [WordOfTheDayEntry], people: [PersonOfTheDayEntry]) {
        let wordURL = DailyResource.url(named: "WordOfTheDay")
            ?? Bundle.module.url(forResource: "WordOfTheDay", withExtension: "json")
            ?? Bundle.module.url(forResource: "WordOfTheDay", withExtension: "json", subdirectory: "Resources")
        let personURL = DailyResource.url(named: "PersonOfTheDay")
            ?? Bundle.module.url(forResource: "PersonOfTheDay", withExtension: "json")
            ?? Bundle.module.url(forResource: "PersonOfTheDay", withExtension: "json", subdirectory: "Resources")
        return (
            DailyStore.decodeWords(from: wordURL),
            DailyStore.decodePeople(from: personURL)
        )
    }

    @Test func catalogsHave365ValidEntries() {
        let (words, people) = catalogs
        let issues = DailyValidation.validate(words: words, people: people)
        if !issues.isEmpty {
            let message = issues.map { "\($0.path): \($0.message)" }.joined(separator: "\n")
            Issue.record(Comment(rawValue: message))
        }
        #expect(words.count == 365)
        #expect(people.count == 365)
        #expect(issues.isEmpty)
    }

    @Test func everyPersonHasASource() {
        let (_, people) = catalogs
        #expect(people.count == 365)
        for person in people {
            #expect(!(person.sourceURL.host?.isEmpty ?? true))
            let scheme = person.sourceURL.scheme?.lowercased()
            #expect(scheme == "https" || scheme == "http")
        }
    }

    @Test func storePickIsStableForAFixedDate() {
        let (words, people) = catalogs
        let store = DailyStore(words: words, people: people)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 16
        comps.hour = 10
        let date = cal.date(from: comps)!
        let wordA = store.word(on: date, calendar: cal)
        let wordB = store.word(on: date, calendar: cal)
        let personA = store.person(on: date, calendar: cal)
        let personB = store.person(on: date, calendar: cal)
        #expect(wordA == wordB)
        #expect(personA == personB)
        #expect(wordA != nil)
        #expect(personA != nil)
    }
}
#endif
