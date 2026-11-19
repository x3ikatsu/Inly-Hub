// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

import Foundation

nonisolated enum DailyValidation {
    nonisolated struct Issue: Equatable, Sendable {
        var path: String
        var message: String
    }

    static let expectedCount = 365

    static func validate(words: [WordOfTheDayEntry], people: [PersonOfTheDayEntry]) -> [Issue] {
        validateWords(words) + validatePeople(people)
    }

    static func validateWords(_ words: [WordOfTheDayEntry]) -> [Issue] {
        var issues: [Issue] = []
        if words.count != expectedCount {
            issues.append(.init(path: "words", message: "Expected \(expectedCount) words, found \(words.count)."))
        }
        var seenIDs = Set<String>()
        var seenWords = Set<String>()
        for (i, entry) in words.enumerated() {
            let path = "words[\(i)]"
            issues.append(contentsOf: requireNonEmpty([
                ("\(path).id", entry.id),
                ("\(path).word", entry.word),
                ("\(path).pronunciation", entry.pronunciation),
                ("\(path).partOfSpeech", entry.partOfSpeech),
                ("\(path).definition", entry.definition),
                ("\(path).origin", entry.origin),
                ("\(path).prompt", entry.prompt)
            ]))
            let idKey = entry.id.lowercased()
            if !idKey.isEmpty, !seenIDs.insert(idKey).inserted {
                issues.append(.init(path: "\(path).id", message: "Duplicate id '\(entry.id)'."))
            }
            let wordKey = entry.word.lowercased()
            if !wordKey.isEmpty, !seenWords.insert(wordKey).inserted {
                issues.append(.init(path: "\(path).word", message: "Duplicate word '\(entry.word)'."))
            }
        }
        return issues
    }

    static func validatePeople(_ people: [PersonOfTheDayEntry]) -> [Issue] {
        var issues: [Issue] = []
        if people.count != expectedCount {
            issues.append(.init(path: "people", message: "Expected \(expectedCount) people, found \(people.count)."))
        }
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        var seenSources = Set<String>()
        for (i, entry) in people.enumerated() {
            let path = "people[\(i)]"
            issues.append(contentsOf: requireNonEmpty([
                ("\(path).id", entry.id),
                ("\(path).name", entry.name),
                ("\(path).years", entry.years),
                ("\(path).who", entry.who),
                ("\(path).story", entry.story)
            ]))
            let scheme = entry.sourceURL.scheme?.lowercased() ?? ""
            if scheme != "https" && scheme != "http" {
                issues.append(.init(path: "\(path).sourceURL", message: "Source must be an http(s) URL."))
            }
            if entry.sourceURL.host?.isEmpty ?? true {
                issues.append(.init(path: "\(path).sourceURL", message: "Source URL is missing a host."))
            }
            if let quote = entry.quote, quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(path: "\(path).quote", message: "Quote, if present, must not be empty."))
            }
            let idKey = entry.id.lowercased()
            if !idKey.isEmpty, !seenIDs.insert(idKey).inserted {
                issues.append(.init(path: "\(path).id", message: "Duplicate id '\(entry.id)'."))
            }
            let nameKey = entry.name.lowercased()
            if !nameKey.isEmpty, !seenNames.insert(nameKey).inserted {
                issues.append(.init(path: "\(path).name", message: "Duplicate name '\(entry.name)'."))
            }
            // Sources may repeat a domain, but the exact URL should still be a real page;
            // repeating the exact same URL for two people is usually a copy-paste error.
            let sourceKey = entry.sourceURL.absoluteString
            if !seenSources.insert(sourceKey).inserted {
                issues.append(.init(path: "\(path).sourceURL", message: "Duplicate source URL."))
            }
        }
        return issues
    }

    private static func requireNonEmpty(_ fields: [(String, String)]) -> [Issue] {
        fields.compactMap { path, value in
            value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? Issue(path: path, message: "Field is empty.")
                : nil
        }
    }
}
