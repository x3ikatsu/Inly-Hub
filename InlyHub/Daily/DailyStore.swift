// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

import Combine
import Foundation

/// Loads the bundled catalogs once and answers the deterministic daily pick.
///
/// Selection uses `Calendar.current` by default (the user's time zone and
/// calendar). No network call is made at load or at pick time.
@MainActor
final class DailyStore: ObservableObject {
    static let shared = DailyStore()

    let words: [WordOfTheDayEntry]
    let people: [PersonOfTheDayEntry]
    let loadIssues: [DailyValidation.Issue]

    init(words: [WordOfTheDayEntry], people: [PersonOfTheDayEntry]) {
        self.words = words
        self.people = people
        self.loadIssues = DailyValidation.validate(words: words, people: people)
    }

    /// Loads bundled JSON from `bundle`. Pass a custom bundle or file URLs in tests.
    convenience init(bundle: Bundle, wordURL: URL? = nil, personURL: URL? = nil) {
        let words = Self.decodeWords(from: wordURL ?? DailyResource.url(named: "WordOfTheDay", bundle: bundle))
        let people = Self.decodePeople(from: personURL ?? DailyResource.url(named: "PersonOfTheDay", bundle: bundle))
        self.init(words: words, people: people)
    }

    convenience init() {
        self.init(bundle: .main)
    }

    var isReady: Bool { !words.isEmpty && !people.isEmpty }

    func word(on date: Date, calendar: Calendar = .current) -> WordOfTheDayEntry? {
        guard !words.isEmpty else { return nil }
        return words[DailyCalendar.entryIndex(for: date, calendar: calendar, count: words.count)]
    }

    func person(on date: Date, calendar: Calendar = .current) -> PersonOfTheDayEntry? {
        guard !people.isEmpty else { return nil }
        return people[DailyCalendar.entryIndex(for: date, calendar: calendar, count: people.count)]
    }

    nonisolated static func decodeWords(from url: URL?) -> [WordOfTheDayEntry] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        if let list = try? JSONDecoder().decode([WordOfTheDayEntry].self, from: data) {
            return list
        }
        if let catalog = try? JSONDecoder().decode(DailyWordCatalog.self, from: data) {
            return catalog.words
        }
        return []
    }

    nonisolated static func decodePeople(from url: URL?) -> [PersonOfTheDayEntry] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        if let list = try? JSONDecoder().decode([PersonOfTheDayEntry].self, from: data) {
            return list
        }
        if let catalog = try? JSONDecoder().decode(DailyPersonCatalog.self, from: data) {
            return catalog.people
        }
        return []
    }
}

enum DailyResource {
    static let wordFileName = "WordOfTheDay"
    static let personFileName = "PersonOfTheDay"

    nonisolated static func url(named name: String, extension ext: String = "json", bundle: Bundle = .main) -> URL? {
        let subdirs: [String?] = [
            nil,
            "Daily",
            "Resources",
            "Daily/Resources",
            "InlyHub/Daily",
            "InlyHub/Daily/Resources"
        ]
        for sub in subdirs {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) {
                return url
            }
        }
        if let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil) {
            if let match = urls.first(where: { $0.deletingPathExtension().lastPathComponent == name }) {
                return match
            }
        }
        // SwiftPM resource bundle, when compiled standalone.
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: name, withExtension: ext) {
            return url
        }
        if let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Resources") {
            return url
        }
        #endif
        return nil
    }
}
