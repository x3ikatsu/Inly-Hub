// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Records search in Inly Admin (CONCEPT, Ry 13 Dec 2026). Core types: records, retrievals, answers.
// Platform-independent (Foundation only) so the same code runs in the Admin app and in the box's unit tests.
// No networking of any kind lives in this folder: a test fails if a networking API is ever named here.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

/// The kinds of private records Ask-your-records searches.
public enum RecordKind: String, Codable, CaseIterable, Sendable {
    case receipt
    case email
    case room
    case note

    /// Short label for a source chip.
    public var chipLabel: String {
        switch self {
        case .receipt: return "Receipt"
        case .email: return "Email"
        case .room: return "Room"
        case .note: return "Note"
        }
    }

    /// Words for the lead-in line of an answer ("From the receipt ...").
    public var phrase: String {
        switch self {
        case .receipt: return "receipt"
        case .email: return "email"
        case .room: return "room history"
        case .note: return "note"
        }
    }
}

/// One record in Inly's own folder. Text is always stored already masked (see SecretGuard).
public struct Record: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var kind: RecordKind
    public var date: Date
    /// True when the record only carries a calendar day (receipts), so no clock time or time zone is shown.
    public var dayOnly: Bool
    public var title: String
    public var body: String
    /// True for built-in example data. The UI labels it as example data.
    public var isExample: Bool

    public init(id: String, kind: RecordKind, date: Date, dayOnly: Bool = true, title: String, body: String, isExample: Bool = false) {
        self.id = id
        self.kind = kind
        self.date = date
        self.dayOnly = dayOnly
        self.title = title
        self.body = body
        self.isExample = isExample
    }

    /// A copy whose title and body can never hold a full card number, password or token.
    public var masked: Record {
        var r = self
        r.title = SecretGuard.mask(title)
        r.body = SecretGuard.mask(body)
        return r
    }

    public var dateText: String { RecordDate.display(date, dayOnly: dayOnly) }
}

public enum RecordDate {
    /// "Dec 9, 2026". Day-only records are shown in UTC so the calendar day never shifts.
    public static func display(_ date: Date, dayOnly: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, yyyy"
        f.timeZone = dayOnly ? TimeZone(identifier: "UTC") : TimeZone.current
        return f.string(from: date)
    }

    /// "2026-12-09" -> noon UTC that day.
    public static func day(_ iso: String) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var c = DateComponents()
        c.year = parts[0]; c.month = parts[1]; c.day = parts[2]; c.hour = 12
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        return cal.date(from: c)
    }
}

/// What the question is after. Used only to pick which lines of a record answer it.
public struct QueryIntent: Equatable, Sendable {
    public var wantsAmount: Bool
    public var wantsDate: Bool
    public var wantsPlace: Bool
}

/// One record's best passage for a question.
public struct Retrieval: Sendable {
    public var record: Record
    /// The passage's lines (already masked). This is the excerpt a source chip shows.
    public var lines: [String]
    /// How much each line matches the question (same length as lines).
    public var lineScores: [Double]
    /// Ranking score (keyword plus optional embedding similarity).
    public var rank: Double
    /// 0...1: how much of the question (weighted by rarity) this passage actually covers.
    public var confidence: Double
    public var intent: QueryIntent
}

/// The index side. Keeps every record on this device; searching never leaves it.
public protocol RecordsIndex: Sendable {
    var recordCount: Int { get }
    func search(_ question: String, limit: Int) -> [Retrieval]
}

/// An optional on-device embedding. The index works without one (keywords only); with one it also ranks by meaning.
public protocol RecordsEmbedder: Sendable {
    func embed(_ text: String) -> [Float]
}

/// The answer side. Builds answers only from retrieved excerpts.
public protocol RecordsAnswerer: Sendable {
    func answer(_ question: String) -> AnswerOutcome
}

/// A source chip: document type, date, short title, and the excerpt it came from.
public struct RecordSource: Identifiable, Hashable, Sendable {
    /// The citation number shown in the answer ([1], [2], ...).
    public var number: Int
    public var id: Int { number }
    public var recordID: String
    public var kind: RecordKind
    public var dateText: String
    public var title: String
    public var excerpt: String
    /// The excerpt lines the answer used.
    public var highlights: [String]
    public var isExample: Bool
}

/// One sentence of an answer and the source it comes from.
public struct AnswerClaim: Hashable, Sendable {
    public var text: String
    public var sourceNumber: Int
    /// True for the "From the receipt ..." lead-in; false for lines lifted from the excerpt.
    public var isLead: Bool
}

public struct Answer: Sendable {
    public var claims: [AnswerClaim]
    public var sources: [RecordSource]
    public var confidence: Double

    /// Plain text with citations, for copying and tests.
    public var plainText: String {
        claims.map { c in c.isLead ? "\(c.text) [\(c.sourceNumber)]" : "- \(c.text) [\(c.sourceNumber)]" }.joined(separator: "\n")
    }
}

public enum AnswerOutcome: Sendable {
    case answered(Answer)
    /// Nothing in the records says. The UI shows "I don't know".
    case unknown
    /// The question asks for a secret. Nothing is searched or shown.
    case refused(reason: String)
}
