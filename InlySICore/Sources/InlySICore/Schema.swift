// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlySICore schema v1: the shared vocabulary every Inly SI feature and every future Inly product speaks.
// Portable spec: ios/InlySICore/spec/inly-si-core.v1.json. Stamps match the sync protocol's SyncStamp {ms, c, d}.

import Foundation

public enum InlySICoreSchema {
    /// Bumped only for breaking changes to stored records. Readers must ignore unknown fields.
    public static let version = 1
    /// Semantic version of the Swift API.
    public static let api = "1.0.0"
    public static let id = "inly.si.core"
    /// Sync namespace (INLY-SYNC-PROTOCOL v1 prefix "si."). Only facts marked syncable, and only with the user's opt-in.
    public static let syncPrefix = "si.core.fact:"
}

/// A feature that reads from or writes to the core. Open set: new products add their own ids ("luv.match", "implant.signal").
public struct CoreFeature: RawRepresentable, Hashable, Codable, Sendable, Comparable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ raw: String) { self.rawValue = raw }
    public init(stringLiteral value: String) { self.rawValue = value }
    public var description: String { rawValue }
    public static func < (a: CoreFeature, b: CoreFeature) -> Bool { a.rawValue < b.rawValue }

    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }

    // Engine and safety
    public static let engine: CoreFeature = "si.engine"
    public static let unsureGate: CoreFeature = "si.unsure-gate"
    // Inly SI, finished
    public static let chat: CoreFeature = "si.chat"
    public static let memoryNotes: CoreFeature = "si.memory-notes"
    public static let companionNotes: CoreFeature = "si.companion-notes"
    public static let futureSelf: CoreFeature = "si.future-self"
    public static let forYou: CoreFeature = "si.for-you"
    public static let maps: CoreFeature = "si.maps"
    public static let calmMap: CoreFeature = "si.calm-map"
    public static let calmWhisper: CoreFeature = "si.calm-whisper"
    public static let calm: CoreFeature = "si.calm"
    public static let liveActivity: CoreFeature = "si.live-activity"
    public static let sessions: CoreFeature = "si.sessions"
    public static let music: CoreFeature = "si.music"
    public static let daily: CoreFeature = "si.daily"
    public static let health: CoreFeature = "si.health"
    public static let goals: CoreFeature = "admin.goals"
    public static let overnightQueue: CoreFeature = "admin.overnight-queue"
    public static let bloodbook: CoreFeature = "bb.bloodbook"
    public static let rr: CoreFeature = "rr.world"
    // In progress elsewhere (stubs until they land)
    public static let headlineCheckIns: CoreFeature = "admin.headline-checkins"
    public static let memoryTidy: CoreFeature = "si.memory-tidy"
    public static let checkInTracking: CoreFeature = "admin.checkin-tracking"
    public static let livePicture: CoreFeature = "si.live-picture"
    public static let livingWorlds: CoreFeature = "bb.living-worlds"
    public static let sourceConfidence: CoreFeature = "si.source-confidence"
    public static let shapedAnswers: CoreFeature = "si.shaped-answers"
    public static let focusOnMe: CoreFeature = "si.focus-on-me"
    public static let sync: CoreFeature = "si.sync"
    public static let screenSearch: CoreFeature = "si.screen-search"
    public static let adaptiveRed: CoreFeature = "si.adaptive-red"
    public static let networkLedger: CoreFeature = "si.network-ledger"
    public static let inlyDoctor: CoreFeature = "admin.inly-doctor"
    public static let weeklyCheckIn: CoreFeature = "si.weekly-checkin"
    public static let workFocus: CoreFeature = "si.work-focus"
    // The core itself (forget receipts, tidy reports)
    public static let core: CoreFeature = "si.core"
}

/// What kind of knowledge a record is. Domains decide what may flow between features.
public enum CoreDomain: String, Codable, CaseIterable, Sendable, Comparable {
    case conversation   // chat turns, routes, never the raw text unless a feature owns it
    case memory         // things the person told Inly SI to remember
    case wellbeing      // Health-derived, calm, sleep, mood: never mixed with story without a bridge
    case location       // saved places, travel, calm map
    case calendar       // calendar and reminders
    case music          // now playing, mood from music
    case story          // Bloodbook and RR choices and worlds (fiction)
    case goals          // Goals, overnight queue, Future Self intentions
    case usage          // which features were used and when (no content)
    case voice          // focus on me transcripts, whisper voice
    case device         // engine, memory, thermal, sync state

    public static func < (a: CoreDomain, b: CoreDomain) -> Bool { a.rawValue < b.rawValue }

    public var label: String {
        switch self {
        case .conversation: return "Conversations"
        case .memory: return "Things you asked it to remember"
        case .wellbeing: return "Wellbeing and Health"
        case .location: return "Places"
        case .calendar: return "Calendar and reminders"
        case .music: return "Music"
        case .story: return "Bloodbook and RR"
        case .goals: return "Goals"
        case .usage: return "How you use Inly"
        case .voice: return "Voice"
        case .device: return "This iPhone"
        }
    }

    /// Sensitive domains are never shared across features until the person turns them on.
    public var sensitive: Bool {
        switch self {
        case .wellbeing, .location, .calendar, .story, .voice: return true
        default: return false
        }
    }

    /// Walled domains need an explicit bridge to flow into each other (story never colors wellbeing by default, and back).
    public static let walled: Set<CoreDomain> = [.wellbeing, .story]
}

/// Encodes [CoreDomain: X] as a JSON object ({"story": false}), as the portable spec says.
extension CoreDomain: CodingKeyRepresentable {}

public enum CoreSensitivity: String, Codable, Sendable, Comparable {
    case normal
    case sensitive
    /// Crisis-turn records never leave the feature that wrote them, whatever the permissions say.
    case crisis

    private var rank: Int { self == .normal ? 0 : self == .sensitive ? 1 : 2 }
    public static func < (a: CoreSensitivity, b: CoreSensitivity) -> Bool { a.rank < b.rank }
}

/// Hybrid logical clock stamp, identical in shape to the sync protocol's SyncStamp {ms, c, d}.
public struct CoreStamp: Codable, Hashable, Sendable, Comparable {
    public var ms: Int64
    public var c: Int
    public var d: String
    public init(ms: Int64, c: Int, d: String) { self.ms = ms; self.c = c; self.d = d }
    public static func < (a: CoreStamp, b: CoreStamp) -> Bool {
        if a.ms != b.ms { return a.ms < b.ms }
        if a.c != b.c { return a.c < b.c }
        return a.d < b.d
    }
}

public final class CoreClock: @unchecked Sendable {
    private let lock = NSLock()
    private var last = CoreStamp(ms: 0, c: 0, d: "")
    public let device: String
    public init(device: String) { self.device = device }

    public func now(_ date: Date = Date()) -> CoreStamp {
        lock.lock(); defer { lock.unlock() }
        let wall = Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
        if wall > last.ms { last = CoreStamp(ms: wall, c: 0, d: device) } else { last = CoreStamp(ms: last.ms, c: last.c + 1, d: device) }
        return last
    }

    public func observe(_ s: CoreStamp) {
        lock.lock(); defer { lock.unlock() }
        if s > last { last = CoreStamp(ms: s.ms, c: s.c, d: device) }
    }
}

/// Small typed values only. No blobs, no audio, no images.
public enum CoreValue: Codable, Hashable, Sendable, CustomStringConvertible {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        self = .string(try c.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .bool(let b): try c.encode(b)
        }
    }

    public var description: String {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(format: "%.2f", d)
        case .bool(let b): return b ? "yes" : "no"
        }
    }

    public static let maxStringLength = 280
}

public struct CoreSource: Codable, Hashable, Sendable {
    public var feature: CoreFeature
    /// The feature's own reference ("chat:<session>:<message>", "note:<uuid>", "bb:book"). Never the content itself.
    public var ref: String?
    public var eventId: UUID?
    public init(feature: CoreFeature, ref: String? = nil, eventId: UUID? = nil) {
        self.feature = feature; self.ref = ref; self.eventId = eventId
    }
}

/// One thing that happened. Append-only.
public struct CoreEvent: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var schema: Int
    public var stamp: CoreStamp
    public var at: Date
    public var feature: CoreFeature
    public var kind: String
    public var domain: CoreDomain
    public var sensitivity: CoreSensitivity
    /// One short plain line a person can read in "What Inly SI knows" ("Calm session, 6 min").
    public var summary: String?
    public var values: [String: CoreValue]
    /// Idempotency key from the producing feature. The same ref is only recorded once.
    public var sourceRef: String?
}

/// One thing Inly SI believes. Maintained by the nightly tidy.
public struct CoreFact: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var schema: Int
    public var key: String
    public var text: String
    public var domain: CoreDomain
    public var sensitivity: CoreSensitivity
    public var source: CoreSource
    /// 0...1: how sure Inly SI is that this is true.
    public var confidence: Double
    /// 0...1: how much it matters right now. Decays unless the person confirmed it.
    public var salience: Double
    public var createdAt: Date
    public var confirmedAt: Date
    public var expiresAt: Date?
    public var userConfirmed: Bool
    /// May travel to the person's own paired devices under "si.core.fact:<id>", only with the sync opt-in.
    public var syncable: Bool
    public var stamp: CoreStamp

    public var confidenceWord: String {
        confidence >= 0.8 ? "sure" : confidence >= 0.55 ? "fairly sure" : "unsure"
    }
}

public enum CoreError: Error, Equatable, Sendable {
    case unknownFeature(CoreFeature)
    case undeclaredKind(CoreFeature, String)
    case paused
    case featureOff(CoreFeature)
    case invalid(String)
}

enum CoreText {
    static func clean(_ s: String, max: Int = CoreValue.maxStringLength) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return one.count > max ? String(one.prefix(max - 1)) + "…" : one
    }

    static func normalize(_ s: String) -> String {
        let lowered = s.lowercased().replacingOccurrences(of: "’", with: "'")
        let kept = lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == " " ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    static func words(_ s: String) -> Set<String> {
        Set(normalize(s).split(separator: " ").map(String.init).filter { $0.count > 2 }.map(stem))
    }

    /// Tiny plural/verb stem so "walks" meets "walk". Good enough for ranking, never used for storage.
    static func stem(_ w: String) -> String {
        if w.count > 5, w.hasSuffix("ing") { return String(w.dropLast(3)) }
        if w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss") { return String(w.dropLast()) }
        return w
    }
}
